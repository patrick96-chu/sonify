// Bing-Dong Liu (bingdong)

`timescale 1ns / 1ps
`default_nettype none

module sonify_distance_cost (
    input  logic [8:0]  src_x_i,
    input  logic [7:0]  src_y_i,
    input  logic [8:0]  dst_x_i,
    input  logic [7:0]  dst_y_i,
    output logic [17:0] distance_sq_o
);
    // valid image coordinates give a maximum squared distance of 133802
    logic signed [9:0]  dx;
    logic signed [8:0]  dy;
    assign dx = $signed({1'b0, src_x_i})
              - $signed({1'b0, dst_x_i});
    assign dy = $signed({1'b0, src_y_i})
              - $signed({1'b0, dst_y_i});
    logic        [17:0] dx_sq;
    logic        [17:0] dy_sq;
    assign dx_sq = dx * dx;
    assign dy_sq = dy * dy;
    assign distance_sq_o = dx_sq + dy_sq;
endmodule

`default_nettype wire