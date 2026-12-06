/* Patrick Chu (p96chu)

Packs one seed_ID per cycle into rows of FINAL_TILE_WIDTH seeds (in 128-bit words) for DRAM storage.

*/

`timescale 1ns / 1ps
`default_nettype none

module jfa_seed_pack #(
    FINAL_TILE_WIDTH = 50
) (
    input   wire        clk_i,
    input   wire        rst_i,

    input   wire  [2:0] word_offset_i,      // lower bits of offset_x_q2; index of first seed in row should start at this

    input   wire        seed_v_i,
    input   wire [15:0] seed_i,

    output logic        word_v_o,
    output logic[127:0] word_o
);

    localparam CNT_WIDTH = $clog2(FINAL_TILE_WIDTH);

    logic         [127:0] word_q, word_d;
    logic [CNT_WIDTH-1:0] seed_cnt_q, seed_cnt_d;

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            seed_cnt_q  <= '0;
        end else begin
            word_q      <= word_d;
            seed_cnt_q  <= seed_cnt_d;
        end
    end

    logic [2:0] index;
    logic last_seed;
    always_comb begin
        word_d      = word_q;
        seed_cnt_d  = seed_cnt_q;
        word_v_o    = '0;

        index = 3'(seed_cnt_q) + word_offset_i;
        last_seed = (seed_cnt_q == CNT_WIDTH'(FINAL_TILE_WIDTH - 1));

        if (!rst_i && seed_v_i) begin
            word_d[16*index +: 16] = seed_i;
            seed_cnt_d = last_seed ? '0 : seed_cnt_q + CNT_WIDTH'(1);

            word_v_o = (last_seed || (index == 3'd7));
        end

        word_o = word_d;
    end
endmodule

`default_nettype wire
