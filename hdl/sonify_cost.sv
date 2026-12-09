// Bing-Dong Liu (bingdong)

`timescale 1ns / 1ps
`default_nettype none

module sonify_cost (
    input  logic [23:0] src_rgb_i,
    input  logic [8:0]  src_x_i,
    input  logic [7:0]  src_y_i,
    input  logic [23:0] dst_rgb_i,
    input  logic [8:0]  dst_x_i,
    input  logic [7:0]  dst_y_i,
    output logic [18:0] cost_o
);
    logic [17:0] rgb_cost;
    logic [17:0] distance_sq;

    sonify_rgb_cost rgb_cost_inst (
        .src_rgb_i (src_rgb_i),
        .dst_rgb_i (dst_rgb_i),
        .cost_o    (rgb_cost)
    );

    sonify_distance_cost distance_cost_inst (
        .src_x_i       (src_x_i),
        .src_y_i       (src_y_i),
        .dst_x_i       (dst_x_i),
        .dst_y_i       (dst_y_i),
        .distance_sq_o (distance_sq)
    );
    // lambda is 1 and the maximum combined cost is 328877
    assign cost_o = {1'b0, rgb_cost} + {1'b0, distance_sq};
endmodule

`default_nettype wire