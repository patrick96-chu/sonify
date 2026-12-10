// Bing-Dong Liu (bingdong)

`timescale 1ns / 1ps
`default_nettype none

module sonify_lfsr (
    input  wire         clk_i,
    input  wire         rst_i,
    input  wire         advance_i,
    output logic [16:0] random_o
);
    logic [63:0] state_q;
    assign random_o = state_q[16:0];

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            state_q <= 64'h9e3779b97f4a7c15; // hopefully random
        end else if (advance_i) begin
            state_q <= {state_q[31:0],
                        state_q[63:32] ^ state_q[62:31] ^
                        state_q[60:29] ^ state_q[59:28]};
        end
    end
endmodule

`default_nettype wire