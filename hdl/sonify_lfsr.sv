// Bing-Dong Liu (bingdong)

`timescale 1ns / 1ps
`default_nettype none

module sonify_lfsr (
    input  wire         clk_i,
    input  wire         rst_i,
    input  wire         advance_i,
    output logic [16:0] random_o
);
    logic [32:0] state_q;
    assign random_o = state_q[16:0];

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            state_q <= 1;
        end else if (advance_i) begin
            state_q <= {state_q[31:0],
                        state_q[32] ^ state_q[19]};
        end
    end
endmodule

`default_nettype wire