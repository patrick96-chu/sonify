/* Patrick Chu (p96chu)

Top-level controller for JFA.

Manages active cache, control signals for submodules.

*/

`include "include/definitions.sv"

`timescale 1ns / 1ps
`default_nettype none

module jfa_top
    import definitions::*;
(
    input   wire        clk_i,
    input   wire        rst_i,

    input   wire        new_tile_i,             // pulse on new tile's seeds being prefetched
    input   wire [10:0] offset_x_i,
    input   wire  [9:0] offset_y_i,

    input   wire        prefetch_empty_i,
    input   wire[127:0] prefetch_data_i,
    output logic        prefetch_rd_en_o,

    output logic        miss_req_o,
    output logic [15:0] miss_seed_o,
    input   wire        miss_data_v_i,
    input   wire [54:0] miss_data_i,

    output logic        new_seed_v_o,
    output logic [15:0] new_seed_o,
    output logic        rgb_word_v_o,
    output logic[127:0] rgb_word_o,

    output logic        overflow_o,
    output logic        error_o
);

    // prefetch table: only begin after PASS_4 of previous tile completed (empty input fifo)
    logic         prefetch_data_v_q, prefetch_data_v_d;
    logic [127:0] prefetch_data_q, prefetch_data_d;
    logic   [3:0] prefetch_data_cnt_q, prefetch_data_cnt_d;
    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            prefetch_data_v_q   <= '0;
            prefetch_data_cnt_q <= '0;
        end else begin
            prefetch_data_v_q   <= prefetch_data_v_d;
            prefetch_data_cnt_q <= prefetch_data_cnt_d;
        end

        prefetch_data_q <= prefetch_data_d;
    end

    logic         prefetch_seed_v, prefetch_seed_r, prefetch_seed_a;
    logic [15:0]  prefetch_seed;
    always_comb begin
        prefetch_rd_en_o    = '0;

        prefetch_data_v_d   = '0;
        prefetch_data_d     = prefetch_data_q;
        prefetch_data_cnt_d = prefetch_data_cnt_q;

        prefetch_seed_v     = prefetch_data_cnt_q > '0;
        prefetch_seed_r     = table_ready[~active_table_q] && !input_full && !input_rst_busy;
        prefetch_seed_a     = prefetch_seed_v && prefetch_seed_r;
        prefetch_seed       = prefetch_data_q[15:0];

        // assume animation controller does not present next tile while still populating table
        if (!prefetch_data_v_q && !prefetch_seed_v && state_q != PASS_4 && !prefetch_empty_i) begin
            prefetch_data_v_d   = 1'b1;
            prefetch_rd_en_o    = 1'b1;
        end

        if (prefetch_data_v_q) begin
            prefetch_data_d     = prefetch_data_i;
            prefetch_data_cnt_d = 4'd8;
        end else if (prefetch_seed_a) begin
            prefetch_data_d     = prefetch_data_q >> 16;
            prefetch_data_cnt_d = prefetch_data_cnt_q - 4'(1);

            // writing to input_tile handled by module instantiation
        end
    end

    logic        input_rst_busy;
    logic        input_rd_en;
    logic [15:0] input_dout;
    logic        input_full, input_empty;
    xpm_fifo_sync_wrapper #(
        .DEPTH(4096),
        .WIDTH(16)
    ) input_tile (
        .clk_i,
        .rst_i,
        .rst_busy_o(input_rst_busy),

        .wr_en_i   (prefetch_seed_a),
        .din_i     (prefetch_seed),
        .rd_en_i   (input_rd_en),
        .dout_o    (input_dout),

        .full_o    (input_full),
        .empty_o   (input_empty)
    );



    // seed tables: lookups from active_table, prefetching to !active_table
    // assume active_table_q does not change while table operations are processing
    logic        active_table_q, active_table_d;
    logic  [1:0] table_ready;
    logic  [1:0] miss_req;
    logic [15:0] miss_seed [1:0];
    logic [15:0] lookup_seed;
    logic [71:0] lookup_cand [1:0], lookup_data;
    logic  [1:0] overflow;
    logic  [1:0] table_error;

    genvar t;
    generate
        for (t = 0; t < 2; t++) begin
            logic is_active = active_table_q == 1'(t);

            jfa_seed_table #(
                .WAYS    (JFA_TABLE_WAYS),
                .SETS    (JFA_TABLE_SETS),
                .CAM_SIZE(JFA_CAM_SIZE)
            ) seed_table (
                .clk_i,
                .rst_i            (rst_i || (new_tile_i && !is_active)),
                .ready_o          (table_ready[t]),

                .prefetch_seed_v_i(prefetch_seed_a && !is_active),
                .prefetch_seed_i  (prefetch_seed),

                .miss_req_o       (miss_req[t]),
                .miss_seed_o      (miss_seed[t]),
                .miss_data_v_i    (miss_data_v_i && !is_active),
                .miss_data_i      (miss_data_i),

                .lookup_seed_v_i  (lookup_seed_v_q && is_active),
                .lookup_seed_i    (lookup_seed),
                .lookup_data_o    (lookup_cand[t]),

                .overflow_o       (overflow[t]),
                .error_o          (table_error[t])
            );
        end
    endgenerate

    always_comb begin
        miss_req_o  = |miss_req;
        miss_seed_o = active_table_q ? miss_seed[0] : miss_seed[1];
        lookup_data = active_table_q ? lookup_cand[1] : lookup_cand[0];
        overflow_o  = |overflow;
    end



    // transistion between states when last seed enters destination buffer(s)
    typedef enum {IDLE, PASS_4, PASS_2, PASS_1, RGB} jfa_s;
    jfa_s state_q, state_d;

    logic [10:0] offset_x_q, offset_x_q2, offset_x_d2;
    logic  [9:0] offset_y_q, offset_y_q2, offset_y_d2;

    localparam CELL_CNT_WIDTH = $clog2(JFA_TILE_WIDTH * JFA_TILE_WIDTH) + 1;
    logic [CELL_CNT_WIDTH-1:0] orig_cnt_q, orig_cnt_d, dest_cnt_q, dest_cnt_d;

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            state_q <= IDLE;

            active_table_q <= 1'b1;

            orig_cnt_q <= '0;
            dest_cnt_q <= '0;

            lookup_seed_v_q <= '0;
        end else begin
            state_q <= state_d;

            active_table_q <= active_table_d;

            orig_cnt_q <= orig_cnt_d;
            dest_cnt_q <= dest_cnt_d;

            lookup_seed_v_q <= lookup_seed_v_d;

            if (new_tile_i) begin
                // q for tile currently prefetching seed/data
                offset_x_q <= offset_x_i;
                offset_y_q <= offset_y_i;
            end
            offset_x_q2 <= offset_x_d2;
            offset_y_q2 <= offset_y_d2;
        end
    end

    logic doing_pass = (state_q == PASS_4 || state_q == PASS_2 || state_q == PASS_1);
    logic error_state, error_underflow, error_extra;
    always_comb begin
        error_state     = '0;
        error_underflow = '0;
        error_extra     = '0;

        state_d         = state_q;
        active_table_d  = active_table_q;

        orig_cnt_d      = orig_cnt_q;
        dest_cnt_d      = dest_cnt_q;

        new_pass        = '0;
        offset_x        = offset_x_q2;
        offset_y        = offset_y_q2;
        step_size       = '0;
        offset_x_d2     = offset_x_q2;
        offset_y_d2     = offset_y_q2;

        lookup_seed_v_d = '0;
        lookup_seed     = inter_dout;
        input_rd_en     = '0;
        inter_rd_en     = '0;

        new_seed_v_o    = '0;
        new_seed_o      = best_seed;

        case (state_q)
            IDLE: begin
                if (input_full && table_ready[~active_table_q]) begin
                    state_d         = PASS_4;
                    active_table_d  = ~active_table_q;

                    orig_cnt_d  = CELL_CNT_WIDTH'(JFA_TILE_WIDTH * JFA_TILE_WIDTH);
                    dest_cnt_d  = CELL_CNT_WIDTH'((JFA_TILE_WIDTH - 8) * (JFA_TILE_WIDTH - 8));

                    new_pass    = 1'b1;
                    offset_x    = offset_x_q;
                    offset_y    = offset_y_q;
                    step_size   = 2'b11;
                    offset_x_d2 = offset_x_q;
                    offset_y_d2 = offset_y_q;
                end
            end

            PASS_4: begin
                error_underflow = (orig_cnt_q > '0) && input_empty;
                error_extra     = (orig_cnt_q == '0) && !input_empty;
                lookup_seed_v_d = (orig_cnt_q > '0) && table_ready[active_table_q] && !input_empty && !input_rst_busy;
                lookup_seed = input_dout;

                if (lookup_seed_v_d) begin
                    orig_cnt_d  = orig_cnt_q - CELL_CNT_WIDTH'(1);
                    input_rd_en = 1'b1;
                end


                if (best_seed_v) begin
                    dest_cnt_d = dest_cnt_q - CELL_CNT_WIDTH'(1);

                    if (dest_cnt_q == CELL_CNT_WIDTH'(1)) begin
                        state_d = PASS_2;

                        orig_cnt_d  = CELL_CNT_WIDTH'((JFA_TILE_WIDTH - 8) * (JFA_TILE_WIDTH - 8));
                        dest_cnt_d  = CELL_CNT_WIDTH'((JFA_TILE_WIDTH - 12) * (JFA_TILE_WIDTH - 12));

                        new_pass    = 1'b1;
                        offset_x    = offset_x_q2;
                        offset_y    = offset_y_q2;
                        step_size   = 2'b01;
                    end
                end
            end

            PASS_2: begin
                error_underflow = (orig_cnt_q > '0) && inter_empty;
                lookup_seed_v_d = (orig_cnt_q > '0) && table_ready[active_table_q] && !inter_empty && !inter_rst_busy;
                lookup_seed = inter_dout;

                if (lookup_seed_v_d) begin
                    orig_cnt_d = orig_cnt_q - CELL_CNT_WIDTH'(1);
                    inter_rd_en = 1'b1;
                end

                if (best_seed_v) begin
                    dest_cnt_d = dest_cnt_q - CELL_CNT_WIDTH'(1);

                    if (dest_cnt_q == CELL_CNT_WIDTH'(1)) begin
                        state_d = PASS_1;

                        orig_cnt_d  = CELL_CNT_WIDTH'((JFA_TILE_WIDTH - 12) * (JFA_TILE_WIDTH - 12));
                        dest_cnt_d  = CELL_CNT_WIDTH'((JFA_TILE_WIDTH - 14) * (JFA_TILE_WIDTH - 14));

                        new_pass    = 1'b1;
                        offset_x    = offset_x_q2;
                        offset_y    = offset_y_q2;
                        step_size   = 2'b00;
                    end
                end
            end

            PASS_1: begin
                error_underflow = (orig_cnt_q > '0) && inter_empty;
                lookup_seed_v_d = (orig_cnt_q > '0) && table_ready[active_table_q] && !inter_empty && !inter_rst_busy;

                if (lookup_seed_v_d) begin
                    orig_cnt_d = orig_cnt_q - CELL_CNT_WIDTH'(1);
                    inter_rd_en = 1'b1;
                end

                if (best_seed_v) begin
                    new_seed_v_o = 1'b1;
                    dest_cnt_d = dest_cnt_q - CELL_CNT_WIDTH'(1);

                    if (dest_cnt_q == CELL_CNT_WIDTH'(1)) begin
                        state_d = RGB;

                        orig_cnt_d  = CELL_CNT_WIDTH'((JFA_TILE_WIDTH - 14) * (JFA_TILE_WIDTH - 14));
                        dest_cnt_d  = CELL_CNT_WIDTH'((JFA_TILE_WIDTH - 14) * (JFA_TILE_WIDTH - 14));
                    end
                end
            end

            RGB: begin
                error_underflow = (orig_cnt_q > '0) && inter_empty;
                lookup_seed_v_d = (orig_cnt_q > '0) && table_ready[active_table_q] && !inter_empty && !inter_rst_busy;

                if (lookup_seed_v_d) begin
                    orig_cnt_d = orig_cnt_q - CELL_CNT_WIDTH'(1);
                    inter_rd_en = 1'b1;
                end

                if (lookup_seed_v_q3) begin
                    dest_cnt_d = dest_cnt_q - CELL_CNT_WIDTH'(1);

                    if (dest_cnt_q == CELL_CNT_WIDTH'(1)) begin
                        state_d = IDLE;

                        orig_cnt_d  = CELL_CNT_WIDTH'((JFA_TILE_WIDTH - 14) * (JFA_TILE_WIDTH - 14));
                        dest_cnt_d  = CELL_CNT_WIDTH'((JFA_TILE_WIDTH - 14) * (JFA_TILE_WIDTH - 14));
                    end
                end
            end
            default: begin
                state_d = state_q;
                error_state = 1'b1;
            end
        endcase
    end



    logic lookup_seed_v_d, lookup_seed_v_q, lookup_seed_v_q3;
    pipeliner #(
        .WIDTH (1),
        .STAGES(2)
    ) lookup_seed_v_2 (
        .clk_i,
        .rst_i,
        .data_d(lookup_seed_v_q),
        .data_q(lookup_seed_v_q3)
    );

    logic                      new_pass;
    logic               [10:0] offset_x;
    logic                [9:0] offset_y;
    logic                [1:0] step_size;
    logic signed        [11:0] center_x;
    logic signed        [10:0] center_y;
    logic                      candidates_v;
    logic [JFA_DATA_WIDTH-1:0] candidates [8:0];
    jfa_stencil #(
        .MAX_TILE_WIDTH(JFA_TILE_WIDTH),
        .DATA_WIDTH    (JFA_DATA_WIDTH)
    ) stencil (
        .clk_i,

        .new_pass_i    (new_pass),
        .offset_x_i    (offset_x),
        .offset_y_i    (offset_y),
        .step_size_i   (step_size),
        .seed_data_v_i (lookup_seed_v_q3 && doing_pass),
        .seed_data_i   (lookup_data[47:0]),

        .center_x_o    (center_x),
        .center_y_o    (center_y),
        .candidates_v_o(candidates_v),
        .candidates_o  (candidates)
    );



    logic        best_seed_v;
    logic [15:0] best_seed;
    jfa_comparison #(
        .DATA_WIDTH(JFA_DATA_WIDTH)
    ) compariSON (
        .clk_i,

        .candidates_v_i(candidates_v),
        .center_x_i    (center_x),
        .center_y_i    (center_y),
        .candidates_i  (candidates),
        .best_seed_v_o (best_seed_v),
        .best_seed_o   (best_seed)
    );



    logic        inter_rst_busy;
    logic        inter_rd_en;
    logic [15:0] inter_dout;
    logic        inter_full, inter_empty;
    xpm_fifo_sync_wrapper #(
        .DEPTH(4096),
        .WIDTH(16)
    ) inter_pass_tile (
        .clk_i,
        .rst_i,
        .rst_busy_o(inter_rst_busy),

        .wr_en_i   (best_seed_v && doing_pass),
        .din_i     (best_seed),
        .rd_en_i   (inter_rd_en),
        .dout_o    (inter_dout),

        .full_o    (inter_full),
        .empty_o   (inter_empty)
    );



    jfa_rgb_pack rgb_pack (
        .clk_i,
        .rst_i,

        .rgb_v_i (lookup_seed_v_q3 && state_q == RGB),
        .rgb_i   (lookup_data[71:48]),

        .word_v_o(rgb_word_v_o),
        .word_o  (rgb_word_o)
    );

    assign error_o = |table_error || error_state || error_underflow || error_extra;
endmodule

`default_nettype wire
