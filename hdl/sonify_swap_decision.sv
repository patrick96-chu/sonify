// Bing-Dong Liu (bingdong)

`timescale 1ns / 1ps
`default_nettype none

module sonify_swap_decision (
    input  logic [18:0] cost_a_pa_i,
    input  logic [18:0] cost_b_pb_i,
    input  logic [18:0] cost_a_pb_i,
    input  logic [18:0] cost_b_pa_i,
    output logic        swap_o
);
    logic [19:0] cost_before;
    logic [19:0] cost_after;
    assign cost_before = {1'b0, cost_a_pa_i}
                       + {1'b0, cost_b_pb_i};
    assign cost_after = {1'b0, cost_a_pb_i}
                      + {1'b0, cost_b_pa_i};
    assign swap_o = cost_after < cost_before;
endmodule

`default_nettype wire