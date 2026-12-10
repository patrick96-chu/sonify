// Bing-Dong Liu (bingdong)

`timescale 1ns / 1ps
`default_nettype none

module sonify_id_to_xy (
    input  wire  [15:0] pixel_id_i,
    output logic [8:0]  x_o,
    output logic [7:0]  y_o
);
    logic [32:0] y_prod;
    assign y_prod = pixel_id_i * 17'd104858;
    assign y_o = y_prod >> 25;
    assign x_o = pixel_id_i - y_o * 320;
endmodule

`default_nettype wire