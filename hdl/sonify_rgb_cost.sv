// Bing-Dong Liu (bingdong)

`timescale 1ns / 1ps
`default_nettype none

module sonify_rgb_cost (
    input  wire  [23:0] src_rgb_i,
    input  wire  [23:0] dst_rgb_i,
    output logic [17:0] cost_o
);
    // rgb differences need a sign bit and the total is at most 195075
    logic signed [8:0]  dr;
    assign dr = $signed({1'b0, src_rgb_i[23:16]})
              - $signed({1'b0, dst_rgb_i[23:16]});
    logic signed [8:0]  dg;
    logic signed [8:0]  db;
    assign dg = $signed({1'b0, src_rgb_i[15:8]})
              - $signed({1'b0, dst_rgb_i[15:8]});
    assign db = $signed({1'b0, src_rgb_i[7:0]})
              - $signed({1'b0, dst_rgb_i[7:0]});
    logic        [17:0] dr_sq;
    logic        [17:0] dg_sq;
    logic        [17:0] db_sq;
    assign dr_sq = dr * dr;
    assign dg_sq = dg * dg;
    assign db_sq = db * db;
    assign cost_o = dr_sq + dg_sq + db_sq;
endmodule

`default_nettype wire