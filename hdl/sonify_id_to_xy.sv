// Bing-Dong Liu (bingdong)

`timescale 1ns / 1ps
`default_nettype none

module sonify_id_to_xy (
    input  logic [15:0] pixel_id_i,
    output logic [8:0]  x_o,
    output logic [7:0]  y_o
);
    assign x_o = pixel_id_i % 320;
    assign y_o = pixel_id_i / 320;
endmodule

`default_nettype wire