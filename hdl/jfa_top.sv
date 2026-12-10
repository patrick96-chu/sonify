/* Patrick Chu (p96chu)

Top-level controller for JFA (tile-level).

Manages active cache, control signals for submodules.

Assumes:
- prefetch fifo is fwft
- writeback fifos are never full
*/

`include "definitions.sv"

`timescale 1ns / 1ps
`default_nettype none

module jfa_top
    import definitions::*;
(
    input   wire        clk_i,
    input   wire        rst_i,

    input   wire        new_tile_v_i,           // high when new tile present in prefetch fifo
    input   wire [10:0] offset_x_i,             // coordinate of top left pixel in final 50x50 tile
    input   wire  [9:0] offset_y_i,             // coordinate of top left pixel in final 50x50 tile
    output logic        new_tile_r_o,           // ready to prefetch -> input a new tile

    input   wire        prefetch_empty_i,
    input   wire [15:0] prefetch_dout_i,
    output logic        prefetch_rd_en_o,

    output logic        miss_req_v_o,
    input   wire        miss_req_r_i,
    output logic [15:0] miss_seed_o,

    input   wire        miss_data_v_i,
    output logic        miss_data_r_o,
    input   wire [15:0] miss_data_seed_i,
    input   wire [54:0] miss_data_i,

    input  wire         seed_word_empty_i,
    output logic        seed_word_v_o,
    output logic[127:0] seed_word_o,

    input  wire         rgb_word_empty_i,
    output logic        rgb_word_v_o,
    output logic[127:0] rgb_word_o,

    output logic        overflow_o,
    output logic        fifo_overflow_o,
    output logic        fifo_underflow_o,
    output logic        error_o
);

    localparam CELL_CNT_WIDTH = $clog2(JFA_TILE_WIDTH * JFA_TILE_WIDTH) + 1;

    // v2 (actual prefetch controller)
    // uses counts # of prefetched seeds allows for more parallelization
    // PF_DONE state is waiting for prefetched tile in input_tile to be accepted by JFA
    typedef enum {PF_IDLE, PF_FILL, PF_DONE} pf_e;
    pf_e pf_state_q, pf_state_d;
    logic [CELL_CNT_WIDTH-1:0] pf_cnt_q, pf_cnt_d;

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            pf_cnt_q    <= '0;
            pf_state_q  <= PF_IDLE;

            last_prefetch_seed_q <= 16'hFFFF;
        end else begin
            pf_cnt_q    <= pf_cnt_d;
            pf_state_q  <= pf_state_d;

            last_prefetch_seed_q <= new_tile_a ? 16'hFFFF : (prefetch_seed_a ? prefetch_dout_i : last_prefetch_seed_q);
        end
    end

    logic prefetch_need;
    logic prefetch_seed_r, prefetch_seed_a;
    logic new_tile_a;
    logic [15:0] last_prefetch_seed_q;
    assign prefetch_need    = (prefetch_dout_i != 16'hFFFF) && (last_prefetch_seed_q != prefetch_dout_i);
    assign prefetch_seed_r  = !rst_i && (!prefetch_need || table_ready[~active_table_q]) && !input_full && !input_rst_busy;
    assign prefetch_seed_a  = prefetch_seed_r && (pf_state_q == PF_FILL) && !prefetch_empty_i;
    assign prefetch_rd_en_o = prefetch_seed_a;
    assign new_tile_r_o     = !rst_i && (pf_state_q == PF_IDLE) && !input_rst_busy;
    assign new_tile_a       = new_tile_v_i && new_tile_r_o;
    always_comb begin

        pf_cnt_d    = pf_cnt_q;
        pf_state_d  = pf_state_q;

        case (pf_state_q)
            PF_IDLE: begin
                if (new_tile_a) begin
                    pf_cnt_d   = CELL_CNT_WIDTH'(JFA_TILE_WIDTH * JFA_TILE_WIDTH);
                    pf_state_d = PF_FILL;
                end
            end
            PF_FILL: begin
                if (prefetch_seed_a) begin
                    pf_cnt_d  = pf_cnt_q - CELL_CNT_WIDTH'(1);

                    if (pf_cnt_q == CELL_CNT_WIDTH'(1)) pf_state_d = PF_DONE;
                end
            end
            PF_DONE: if (prefetch_tile_a) pf_state_d = PF_IDLE;
            default: pf_state_d = PF_IDLE;
        endcase
    end



    logic        input_rst_busy;
    logic        input_rd_en;
    logic [15:0] input_dout;
    logic        input_full, input_empty;
    logic        input_overflow, input_underflow;
    xpm_fifo_sync_wrapper #(
        .DEPTH(4096),
        .WIDTH(16)
    ) input_tile (
        .clk_i,
        .rst_i,
        .rst_busy_o(input_rst_busy),

        .wr_en_i   (prefetch_seed_a),
        .din_i     (prefetch_dout_i),
        .rd_en_i   (input_rd_en),
        .dout_o    (input_dout),

        .full_o    (input_full),
        .empty_o   (input_empty),

        .overflow_o (input_overflow),
        .underflow_o(input_underflow)
    );



    // seed tables: lookups from active_table, prefetching to !active_table
    // assume active_table_q does not change while table operations are processing
    logic        active_table_q, active_table_d;
    logic  [1:0] table_ready;
    logic  [1:0] table_idle;
    logic  [1:0] miss_req_v;
    logic [15:0] miss_seed [1:0];
    logic  [1:0] miss_data_r;
    logic [15:0] lookup_seed_q2, lookup_seed_d2;
    logic [71:0] lookup_cand [1:0], lookup_data;
    logic  [1:0] overflow;
    logic  [1:0] table_error;

    genvar t;
    generate
        for (t = 0; t < 2; t++) begin
            logic is_active;
            assign is_active = active_table_q == 1'(t);
            logic rst_q;
            always_ff @(posedge clk_i) rst_q <= rst_i || (new_tile_a && !is_active);
            jfa_seed_table #(
                .WAYS    (JFA_TABLE_WAYS),
                .SETS    (JFA_TABLE_SETS),
                .CAM_SIZE(JFA_CAM_SIZE)
            ) seed_table (
                .clk_i,
                .rst_i            (rst_q),
                .ready_o          (table_ready[t]),
                .idle_o           (table_idle[t]),

                .prefetch_seed_v_i(prefetch_seed_a && !is_active && prefetch_need),
                .prefetch_seed_i  (prefetch_dout_i),

                .miss_req_v_o     (miss_req_v[t]),
                .miss_req_r_i     (miss_req_r_i && !is_active),
                .miss_seed_o      (miss_seed[t]),

                .miss_data_v_i    (miss_data_v_i && !is_active),
                .miss_data_r_o    (miss_data_r[t]),
                .miss_data_seed_i (miss_data_seed_i),
                .miss_data_i      (miss_data_i),

                .lookup_seed_v_i  (lookup_seed_v_q2 && is_active),
                .lookup_seed_i    (lookup_seed_q2),
                .lookup_data_o    (lookup_cand[t]),

                .overflow_o       (overflow[t]),
                .error_o          (table_error[t])
            );
        end
    endgenerate

    assign miss_req_v_o  = miss_req_v[~active_table_q];
    assign miss_seed_o   = miss_seed[~active_table_q];
    assign miss_data_r_o = miss_data_r[~active_table_q];
    assign lookup_data   = lookup_cand[active_table_q];
    assign overflow_o    = |overflow;



    // transistion between states when last seed enters destination buffer(s)
    typedef enum {IDLE, PASS_4, PASS_2, PASS_1, RGB} jfa_e;
    jfa_e jfa_state_q, jfa_state_d;

    logic [10:0] offset_x_q, offset_x_q2, offset_x_d2;
    logic  [9:0] offset_y_q, offset_y_q2, offset_y_d2;

    logic [CELL_CNT_WIDTH-1:0] orig_cnt_q, orig_cnt_d, dest_cnt_q, dest_cnt_d;

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            jfa_state_q <= IDLE;

            active_table_q <= 1'b1;

            orig_cnt_q <= '0;
            dest_cnt_q <= '0;

            lookup_seed_v_q  <= '0;
            lookup_seed_v_q2 <= '0;
        end else begin
            jfa_state_q <= jfa_state_d;

            active_table_q <= active_table_d;

            orig_cnt_q <= orig_cnt_d;
            dest_cnt_q <= dest_cnt_d;

            lookup_seed_v_q  <= lookup_seed_v_d;
            lookup_seed_v_q2 <= lookup_seed_v_q;

            if (new_tile_a) begin
                // q for tile currently prefetching seed/data
                offset_x_q <= offset_x_i;
                offset_y_q <= offset_y_i;
            end
            offset_x_q2 <= offset_x_d2;
            offset_y_q2 <= offset_y_d2;
        end

        lookup_seed_q2 <= lookup_seed_d2;
    end

    logic prefetch_tile_a;
    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            prefetch_tile_a <= '0;
        end else begin
            prefetch_tile_a <= (jfa_state_q == IDLE) && (pf_state_q == PF_DONE) && table_idle[~active_table_q] && seed_word_empty_i && rgb_word_empty_i;
        end
    end

    logic doing_pass;
    logic error_underflow, error_input_size, error_inter_overflow;
    always_comb begin
        doing_pass = (jfa_state_q == PASS_4 || jfa_state_q == PASS_2 || jfa_state_q == PASS_1);

        error_underflow = '0;
        error_input_size = '0;
        error_inter_overflow = doing_pass && best_seed_v && inter_full;

        jfa_state_d     = jfa_state_q;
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
        lookup_seed_d2   = inter_dout;
        input_rd_en     = '0;
        inter_rd_en     = '0;

        case (jfa_state_q)
            IDLE: begin
                if (prefetch_tile_a) begin
                    error_input_size = !input_full;
                    jfa_state_d = PASS_4;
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
                lookup_seed_v_d = (orig_cnt_q > '0) && !input_empty && !input_rst_busy;
                lookup_seed_d2 = input_dout;

                if (lookup_seed_v_d) begin
                    orig_cnt_d  = orig_cnt_q - CELL_CNT_WIDTH'(1);
                    input_rd_en = 1'b1;
                end


                if (best_seed_v) begin
                    dest_cnt_d = dest_cnt_q - CELL_CNT_WIDTH'(1);

                    if (dest_cnt_q == CELL_CNT_WIDTH'(1)) begin
                        jfa_state_d = PASS_2;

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
                lookup_seed_v_d = (orig_cnt_q > '0) && !inter_empty && !inter_rst_busy;
                lookup_seed_d2 = inter_dout;

                if (lookup_seed_v_d) begin
                    orig_cnt_d = orig_cnt_q - CELL_CNT_WIDTH'(1);
                    inter_rd_en = 1'b1;
                end

                if (best_seed_v) begin
                    dest_cnt_d = dest_cnt_q - CELL_CNT_WIDTH'(1);

                    if (dest_cnt_q == CELL_CNT_WIDTH'(1)) begin
                        jfa_state_d = PASS_1;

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
                lookup_seed_v_d = (orig_cnt_q > '0) && !inter_empty && !inter_rst_busy;

                if (lookup_seed_v_d) begin
                    orig_cnt_d = orig_cnt_q - CELL_CNT_WIDTH'(1);
                    inter_rd_en = 1'b1;
                end

                if (best_seed_v) begin
                    dest_cnt_d = dest_cnt_q - CELL_CNT_WIDTH'(1);

                    if (dest_cnt_q == CELL_CNT_WIDTH'(1)) begin
                        jfa_state_d = RGB;

                        orig_cnt_d  = CELL_CNT_WIDTH'((JFA_TILE_WIDTH - 14) * (JFA_TILE_WIDTH - 14));
                        dest_cnt_d  = CELL_CNT_WIDTH'((JFA_TILE_WIDTH - 14) * (JFA_TILE_WIDTH - 14));
                    end
                end
            end

            RGB: begin
                error_underflow = (orig_cnt_q > '0) && inter_empty;
                lookup_seed_v_d = (orig_cnt_q > '0) && !inter_empty && !inter_rst_busy;

                if (lookup_seed_v_d) begin
                    orig_cnt_d = orig_cnt_q - CELL_CNT_WIDTH'(1);
                    inter_rd_en = 1'b1;
                end

                if (lookup_seed_v_q6) begin
                    dest_cnt_d = dest_cnt_q - CELL_CNT_WIDTH'(1);

                    if (dest_cnt_q == CELL_CNT_WIDTH'(1)) begin
                        jfa_state_d = IDLE;

                        orig_cnt_d  = '0;
                        dest_cnt_d  = '0;
                    end
                end
            end
            default: jfa_state_d = IDLE;
        endcase
    end



    logic lookup_seed_v_d, lookup_seed_v_q, lookup_seed_v_q2, lookup_seed_v_q6;
    pipeliner #(
        .WIDTH (1),
        .STAGES(4)
    ) lookup_seed_v_4 (
        .clk_i,
        .rst_i,
        .data_d(lookup_seed_v_q2),
        .data_q(lookup_seed_v_q6)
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
        .seed_data_v_i (lookup_seed_v_q6 && doing_pass),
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
    logic        inter_overflow, inter_underflow;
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
        .empty_o   (inter_empty),

        .overflow_o (inter_overflow),
        .underflow_o(inter_underflow)
    );


    jfa_seed_pack #(
        .FINAL_TILE_WIDTH(JFA_TILE_WIDTH - 14)
    ) seed_pack (
        .clk_i,
        .rst_i,

        .word_offset_i(offset_x_q2[2:0]),

        .seed_v_i     (best_seed_v && jfa_state_q == PASS_1),
        .seed_i       (best_seed),

        .word_v_o     (seed_word_v_o),
        .word_o       (seed_word_o)
    );

    jfa_rgb_pack rgb_pack (
        .clk_i,
        .rst_i,

        .rgb_v_i (lookup_seed_v_q6 && jfa_state_q == RGB),
        .rgb_i   (lookup_data[71:48]),

        .word_v_o(rgb_word_v_o),
        .word_o  (rgb_word_o)
    );



    always_ff @(posedge clk_i) begin
        if (rst_i) error_o <= '0;
        else error_o <= error_o || (|table_error) || error_underflow || error_input_size || error_inter_overflow;
    end

    assign fifo_overflow_o = input_overflow || inter_overflow;
    assign fifo_underflow_o = input_underflow || inter_underflow;
endmodule

`default_nettype wire
