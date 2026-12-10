// Bing-Dong Liu (bingdong)

`timescale 1ns / 1ps
`default_nettype none

module sonify_pixel_sampler (
    input  wire         clk_i,
    input  wire         rst_i,
    input  wire         ready_i,
    output logic        valid_o,
    output logic [15:0] pixel_id_o
);
    logic [16:0] random_bits;
    logic [16:0] candidate;
    logic        in_range;
    logic        advance;

    sonify_lfsr lfsr_inst (
        .clk_i     (clk_i),
        .rst_i     (rst_i),
        .advance_i (advance),
        .random_o  (random_bits)
    );
    assign candidate = random_bits - 1;
    assign in_range = candidate < 57600;
    assign valid_o = !rst_i && in_range;
    assign pixel_id_o = candidate[15:0];
    assign advance = !rst_i && (!in_range || ready_i);
endmodule

`default_nettype wire