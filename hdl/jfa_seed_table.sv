/* Patrick Chu (p96chu)

Hash table mapping seedID[15:0] to {RGB[71:48], valid[47], Y[46:32], X[31:16], seedID[15:0]}.
Resets upon new tile.
Overflow behavior: assert overflow flag. Missing seed on lookup returns invalid data.
Lookup guaranteed 4 cycle latency.

Software benchmark (4-way x 512-set table) on test animation:
Overflows / Tile, Mean: 0.03028846153846154
Overflows / Tile, Max : 5
Overflows / Tile, Mean of Max across frames: 2.2109375

*/

`timescale 1ns / 1ps
`default_nettype none

module jfa_seed_table #(
    WAYS       = 4,
    SETS       = 512,
    CAM_SIZE   = 16
) (
    input   wire        clk_i,
    input   wire        rst_i,                  // must be pulsed at least (SETS) # of cycle before beginning population.
    output logic        ready_o,                // ready to accept prefetch or lookup requests
    output logic        idle_o,                 // no unfulfilled prefetch requests

    input   wire        prefetch_seed_v_i,
    input   wire [15:0] prefetch_seed_i,

    output logic        miss_req_v_o,
    input   wire        miss_req_r_i,
    output logic [15:0] miss_seed_o,

    input   wire        miss_data_v_i,
    output logic        miss_data_r_o,
    input   wire [15:0] miss_data_seed_i,
    input   wire [54:0] miss_data_i,            // {RGB[54:31], Y[30:16], X[15:0]}

    input   wire        lookup_seed_v_i,
    input   wire [15:0] lookup_seed_i,
    output logic [71:0] lookup_data_o,          // {RGB[71:48], valid[47], Y[46:32], X[31:16], seedID[15:0]}

    output logic        overflow_o,
    output logic        error_o                 // illegal operations, unexpected states
);

// register directly before lookup
    logic     [15:0] req_addr_q, req_addr_d;
    always_ff @(posedge clk_i) begin
        req_addr_q <= req_addr_d;
    end

// hash table banks
    logic [WAYS-1:0] rst_done;
    logic     [15:0] addra;
    logic [WAYS-1:0] wea;
    logic     [71:0] doutb [WAYS-1:0];
    genvar bank;
    generate
        for (bank = 0; bank < WAYS; bank++) begin
            jfa_seed_table_bank #(
                .SETS(SETS)
            ) hash_table_bank (
                .clk_i,
                .rst_i,
                .rst_done_o(rst_done[bank]),
                .addra_i(addra),
                .wea_i  (wea[bank]),
                .dina_i (fill_data_q),
                .addrb_i(req_addr_q),
                .doutb_o(doutb[bank])
            );
        end
    endgenerate

    logic [15:0] req_addr_q3;
    pipeliner #(
        .WIDTH (16),
        .STAGES(2)
    ) req_addr_2 (
        .clk_i,
        .rst_i,
        .data_d(req_addr_q),
        .data_q(req_addr_q3)
    );


// CAM
    logic        cam_wen;
    logic [71:0] cam_dout;
    logic        cam_full;
    logic        cam_error;
    jfa_seed_cam #(
        .CAM_SIZE(CAM_SIZE)
    ) cam (
        .clk_i,
        .rst_i,
        .addr_i (req_addr_q),
        .write_addr_i(miss_addr_q),
        .wen_i  (cam_wen),
        .din_i  (fill_data_q),
        .dout_o (cam_dout),
        .full_o (cam_full),
        .error_o(cam_error)
    );

    logic [71:0] cam_dout_q;
    pipeliner #(
        .WIDTH (72),
        .STAGES(1)
    ) cam_dout_1 (
        .clk_i,
        .rst_i,
        .data_d(cam_dout),
        .data_q(cam_dout_q)
    );

// Miss table
    logic        miss_table_lookup_hit;
    logic        miss_table_insert_v;
    logic [15:0] miss_table_insert_seed;
    logic        miss_table_remove_v;
    logic [15:0] miss_table_remove_seed;
    logic miss_table_full, miss_table_empty;
    jfa_miss_table miss_table (
        .clk_i,
        .rst_i,

        .lookup_seed_i(req_addr_q),
        .lookup_hit_o (miss_table_lookup_hit),

        .insert_v_i   (miss_table_insert_v),
        .insert_seed_i(miss_table_insert_seed),

        .remove_v_i   (miss_table_remove_v),
        .remove_seed_i(miss_table_remove_seed),

        .full_o (miss_table_full),
        .empty_o(miss_table_empty)
    );

    logic miss_table_lookup_hit_q;
    pipeliner #(
        .WIDTH (1),
        .STAGES(1)
    ) miss_table_lookup_hit_1 (
        .clk_i,
        .rst_i,
        .data_d(miss_table_lookup_hit),
        .data_q(miss_table_lookup_hit_q)
    );


// main logic
    typedef enum logic [3:0] {INIT, IDLE, PF_LOOKUP, PF_LOOKUP_2, PF_LOOKUP_3, PF_CHECK, PF_REQ, FILL_LOOKUP, FILL_LOOKUP_2, FILL_LOOKUP_3, FILL_CHECK} seed_table_s;

    seed_table_s   state_q, state_d;
    logic [WAYS-1:0] hash_table_bank_hit;
    logic   [71:0] hash_table_dout_q, hash_table_dout_d;
    logic          pf_req_pend_q, pf_req_pend_d;
    logic   [15:0] prefetch_seed_q, prefetch_seed_d;

    logic   [15:0] fill_seed_q, fill_seed_d;
    logic   [54:0] fill_data_q, fill_data_d;
    logic   [15:0] miss_addr_q, miss_addr_d;
    logic [WAYS:0] miss_bank_q, miss_bank_d; // {cam_wen, hash_table_wea[WAYS-1:0]}
    logic          overflow_d;
    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            state_q         <= INIT;

            pf_req_pend_q   <= '0;

            overflow_o      <= '0;
        end else begin
            state_q         <= state_d;

            pf_req_pend_q   <= pf_req_pend_d;

            overflow_o      <= overflow_d;
        end

        hash_table_dout_q   <= hash_table_dout_d;

        prefetch_seed_q     <= prefetch_seed_d;
        fill_seed_q         <= fill_seed_d;
        fill_data_q         <= fill_data_d;
        miss_addr_q         <= miss_addr_d;
        miss_bank_q         <= miss_bank_d;
    end

    logic error_state, error_exist_miss_seed;
    assign ready_o = !rst_i && (state_q == IDLE) && !miss_data_v_i;
    assign idle_o = !rst_i && (state_q == IDLE) && miss_table_empty && !pf_req_pend_q;

    // prefetch miss req acceptance
    logic miss_req_a;
    assign miss_req_v_o = pf_req_pend_q && !miss_table_full && !rst_i;
    assign miss_seed_o = prefetch_seed_q;
    assign miss_req_a = miss_req_v_o && miss_req_r_i;

    assign miss_table_insert_v = miss_req_a;
    assign miss_table_insert_seed = prefetch_seed_q;

    always_comb begin
        state_d = state_q;
        pf_req_pend_d = miss_req_a ? '0 : pf_req_pend_q;
        overflow_d = overflow_o;

        prefetch_seed_d = prefetch_seed_q;
        fill_seed_d = fill_seed_q;
        fill_data_d = fill_data_q;

        error_state = prefetch_seed_v_i && lookup_seed_v_i;
        error_exist_miss_seed = '0;

        addra       = '0;
        wea         = '0;
        req_addr_d  = lookup_seed_i;

        cam_wen     = '0;

        miss_data_r_o = '0;
        miss_table_remove_v = '0;
        miss_table_remove_seed = '0;

        case (state_q)
            INIT: begin
                // waiting for reset done
                if (!rst_i && &rst_done) state_d = IDLE;
            end

            IDLE: begin
                if (miss_data_v_i) begin
                    // process miss seed data
                    miss_data_r_o = 1'b1;

                    req_addr_d = miss_data_seed_i;

                    fill_seed_d = miss_data_seed_i;
                    fill_data_d = miss_data_i;

                    state_d = FILL_LOOKUP;
                end else if (prefetch_seed_v_i) begin
                    // process prefetch request
                    req_addr_d = prefetch_seed_i;

                    prefetch_seed_d = prefetch_seed_i;

                    state_d = PF_LOOKUP;
                end
            end

            PF_LOOKUP: begin
                // waiting for lookup 1
                state_d = PF_LOOKUP_2;
            end
            PF_LOOKUP_2: begin
                // waiting for lookup 2
                state_d = PF_LOOKUP_3;
            end
            PF_LOOKUP_3: begin
                // waiting for lookup 3
                state_d = PF_CHECK;
            end

            PF_CHECK: begin
                if (hash_table_dout_q[47] || cam_dout_q[47] || miss_table_lookup_hit_q) begin
                    // seed already exists or is already being requested
                    state_d = IDLE;
                end else begin
                    pf_req_pend_d = 1'b1;
                    state_d = PF_REQ;
                end
            end

            PF_REQ: begin
                // miss request previously failed
                if (miss_req_a) begin
                    // request success
                    state_d = IDLE;
                end else if (miss_data_v_i) begin
                    // must handle a missed seed fill first
                    miss_data_r_o = 1'b1;

                    req_addr_d = miss_data_seed_i;

                    fill_seed_d = miss_data_seed_i;
                    fill_data_d = miss_data_i;

                    state_d = FILL_LOOKUP;
                end
            end

            FILL_LOOKUP: begin
                // waiting for lookup 1
                state_d = FILL_LOOKUP_2;
            end
            FILL_LOOKUP_2: begin
                // waiting for lookup 2
                state_d = FILL_LOOKUP_3;
            end
            FILL_LOOKUP_3: begin
                // waiting for lookup 3
                state_d = FILL_CHECK;
            end

            FILL_CHECK: begin
                error_exist_miss_seed = hash_table_dout_q[47] || cam_dout_q[47];

                if (miss_bank_q[WAYS] && cam_full) begin
                    overflow_d = 1'b1;
                end

                // write fill data
                addra    = miss_addr_q;
                wea      = miss_bank_q[WAYS-1:0];

                cam_wen  = miss_bank_q[WAYS] && !cam_full;

                miss_table_remove_v = 1'b1;
                miss_table_remove_seed = fill_seed_q;

                state_d = pf_req_pend_d ? PF_REQ : IDLE;
            end

            default: state_d = IDLE;
        endcase

        // generic read cycle 4: mux banks
        hash_table_bank_hit = '0;
        hash_table_dout_d = '0;
        miss_bank_d = (WAYS+1)'(1) << WAYS;
        miss_addr_d = req_addr_q3;
        for (int b = WAYS - 1; b >= 0; b--) begin
            hash_table_bank_hit[b] = doutb[b][15:0] == req_addr_q3 && doutb[b][47];
            hash_table_dout_d |= doutb[b] & {72{hash_table_bank_hit[b]}};

            if (!doutb[b][47]) begin
                miss_bank_d = (WAYS+1)'(1) << b;
            end
        end

        // if regular lookup, present data at output
        // if miss, just output invalid
        lookup_data_o = hash_table_dout_q[47] ? hash_table_dout_q :
                        cam_dout_q[47] ? cam_dout_q :
                        {56'b0, 16'hFFFF};
    end

    assign error_o = cam_error || error_state || error_exist_miss_seed;
endmodule

`default_nettype wire
