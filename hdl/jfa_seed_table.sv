/* Patrick Chu (p96chu)

Hash table mapping seedID[15:0] to {RGB[71:48], valid[47], Y[46:32], X[31:16], seedID[15:0]}.
Resets upon new tile.
Overflow behavior: assert overflow flag. Missing seed on lookup returns invalid data.
Lookup guaranteed 2 cycle latency.

Software benchmark (4-way x 512-set table) on test animation:
Overflows / Tile, Mean: 0.03028846153846154
Overflows / Tile, Max : 5
Overflows / Tile, Mean of Max across frames: 2.2109375

TODO: probably cannot hit 30 fps unless allow multiple missing seed requests in parallel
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
    output logic        miss_req_r_i,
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

// hash table banks
    logic [WAYS-1:0] rst_done;
    logic     [15:0] addra, addrb, addrb_q;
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
                .dina_i (miss_data_i),
                .addrb_i(addrb),
                .doutb_o(doutb[bank])
            );
        end
    endgenerate


// CAM
    logic [15:0] cam_addr;
    logic        cam_wen;
    logic [71:0] cam_dout;
    logic        cam_full;
    logic        cam_error;
    jfa_seed_cam #(
        .CAM_SIZE(CAM_SIZE)
    ) cam (
        .clk_i,
        .rst_i,
        .addr_i (cam_addr),
        .wen_i  (cam_wen),
        .din_i  (miss_data_i),
        .dout_o (cam_dout),
        .full_o (cam_full),
        .error_o(cam_error)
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

        .lookup_seed_i(prefetch_seed_i),
        .lookup_hit_o (miss_table_lookup_hit),

        .insert_v_i   (miss_table_insert_v),
        .insert_seed_i(miss_table_insert_seed),

        .remove_v_i   (miss_table_remove_v),
        .remove_seed_i(miss_table_remove_seed),

        .full_o (miss_table_full),
        .empty_o(miss_table_empty)
    );


// main logic
    typedef enum logic[3:0] {INIT, IDLE, PF_LOOKUP, PF_CHECK, PF_REQ, FILL_LOOKUP, FILL_CHECK, FILL_WRIE} seed_table_s;
    seed_table_s   state_q, state_d;
    logic          busy_q, busy_d;
    logic          read_ing_q, read_ing_d;
    logic   [71:0] hash_table_dout_q, hash_table_dout_d;
    logic          prefetch_ing_q2, prefetch_ing_q;
    logic          lookup_ing_q2, lookup_ing_q;

    logic          miss_ing_q, miss_ing_d;
    logic   [15:0] miss_addr_q, miss_addr_d;
    logic [WAYS:0] miss_bank_q, miss_bank_d; // {cam_wen, hash_table_wea[WAYS-1:0]}
    logic          overflow_d;
    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            busy_q          <= '0;
            read_ing_q      <= '0;
            prefetch_ing_q  <= '0;
            lookup_ing_q    <= '0;

            prefetch_ing_q2 <= '0;
            lookup_ing_q2   <= '0;

            miss_ing_q      <= '0;

            overflow_o      <= '0;
        end else begin
            busy_q          <= busy_d;
            read_ing_q      <= read_ing_d;
            prefetch_ing_q  <= accept_prefetch;
            lookup_ing_q    <= accept_lookup;

            prefetch_ing_q2 <= prefetch_ing_q;
            lookup_ing_q2   <= lookup_ing_q;

            miss_ing_q      <= miss_ing_d;

            overflow_o      <= overflow_d;
        end

        hash_table_dout_q   <= hash_table_dout_d;
        addrb_q             <= addrb;
        miss_addr_q         <= miss_addr_d;
        miss_bank_q         <= miss_bank_d;
    end

    logic error_state;
    logic accept_prefetch, accept_lookup;
    assign ready_o = &rst_done && (!busy_q || (prefetch_ing_q2 && (hash_table_dout_q[47] || cam_dout[47])));
    assign accept_prefetch = ready_o && prefetch_seed_v_i && !lookup_seed_v_i;
    assign accept_lookup = ready_o && lookup_seed_v_i && !prefetch_seed_v_i;
    always_comb begin
        busy_d = busy_q;
        overflow_d = overflow_o;

        error_state = prefetch_seed_v_i && lookup_seed_v_i;

        // read 0: request
        addrb = lookup_seed_i;
        cam_addr = lookup_seed_i;
        read_ing_d = '0;
        if (accept_prefetch) begin
            addrb = prefetch_seed_i;
            cam_addr = prefetch_seed_i;
            read_ing_d = 1'b1;
        end else if (accept_lookup) begin
            addrb = lookup_seed_i;
            cam_addr = lookup_seed_i;
            read_ing_d = 1'b1;
        end

        // read 1: mux banks
        miss_bank_d = miss_bank_q;
        miss_addr_d = miss_addr_q;
        hash_table_dout_d = '0;
        if (read_ing_q) begin
            miss_bank_d = (WAYS+1)'(1) << WAYS;
            miss_addr_d = addrb_q;
            for (int b = WAYS - 1; b >= 0; b--) begin
                if (doutb[b][15:0] == addrb_q && doutb[b][47]) begin
                    hash_table_dout_d = doutb[b];
                end

                if (!doutb[b][47]) begin
                    miss_bank_d = (WAYS+1)'(1) << b;
                end
            end
        end

        // read 2: result for hash table, cam present on respective dout_q, miss_table on lookup_hit
        // if prefetching, send miss request
        miss_req_v_o = '0;
        miss_seed_o = miss_addr_q;
        miss_ing_d = miss_ing_q;
        if (prefetch_ing_q2) begin
            if (!(hash_table_dout_q[47] || cam_dout[47] || miss_table_lookup_hit)) begin
                if (miss_bank_q == ((WAYS+1)'(1) << WAYS) && cam_full) begin
                    overflow_d = 1'b1;
                    busy_d = '0;
                end else begin
                    miss_req_v_o = 1'b1;
                    miss_ing_d = 1'b1;
                end
            end else begin
                busy_d = '0;
            end
        end

        // if regular lookup, present data at output
        // if miss, just output invalid
        lookup_data_o = hash_table_dout_q[47] ? hash_table_dout_q :
                        cam_dout[47] ? cam_dout :
                        {56'b0, 16'hFFFF};
        // if (lookup_ing_q2) begin
        //     if (!(hash_table_dout_q[47] || cam_dout[47])) error_o = 1'b1;
        // end else begin
        //     lookup_data_o[47] = '0;
        // end

        // miss request returned: write request
        addra   = '0;
        wea     = '0;
        cam_wen = '0;

        if (miss_data_v_i && miss_ing_q) begin
            miss_ing_d = '0;
            busy_d = '0;

            addra    = miss_addr_q;
            wea      = miss_bank_q[WAYS-1:0];

            cam_addr = miss_addr_q;
            cam_wen  = miss_bank_q[WAYS];

            // dina tied directly to miss_data_i
        end

        if (accept_prefetch) busy_d = 1'b1;

        error_o = cam_error || error_state;
    end
endmodule

`default_nettype wire
