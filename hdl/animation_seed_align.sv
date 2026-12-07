/* Patrick Chu (p96chu)

Packs one memreq_dout [127:0] per cycle into exact 8-word rows of 64 seeds (in 128-bit words) for prefetch_tile FIFO.
Interface named to abstract away this module from animation_schedule

*/

`timescale 1ns / 1ps
`default_nettype none

module animation_seed_align (
    input   wire        clk_i,
    input   wire        rst_i,

    input   wire  [2:0] offset_i,      // number of seeds from first memreq_dout that are actually in tile. may be 1, 3, 5, 7

    input   wire        wr_en_i,
    input   wire[127:0] din_i,

    output logic        align_word_v_o,
    output logic[127:0] align_word_o
);

    logic[127:0] raw_word_q, raw_word_d;
    logic  [3:0] word_cnt_q, word_cnt_d;

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            word_cnt_q  <= '0;
        end else begin
            word_cnt_q  <= word_cnt_d;
        end

        raw_word_q  <= raw_word_d;
    end

    always_comb begin
        raw_word_d      = raw_word_q;
        word_cnt_d      = word_cnt_q;
        align_word_v_o  = '0;

        if (wr_en_i) begin
            raw_word_d = din_i;
            word_cnt_d = (word_cnt_q == 4'(8)) ? '0 : (word_cnt_q + 4'(1));

            align_word_v_o = word_cnt_q > '0;
        end

        case (offset_i[2:1])
            2'd0: align_word_o = {din_i[111:0], raw_word_q[127:112]};
            2'd1: align_word_o = {din_i[ 79:0], raw_word_q[127: 80]};
            2'd2: align_word_o = {din_i[ 47:0], raw_word_q[127: 48]};
            2'd3: align_word_o = {din_i[ 15:0], raw_word_q[127: 16]};
            default: align_word_o = {din_i[111:0], raw_word_q[127:112]};
        endcase
    end
endmodule

`default_nettype wire
