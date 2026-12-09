/* Patrick Chu (p96chu)

Simple parameterizable pipeline delay.

*/

`timescale 1ns / 1ps
`default_nettype none

module pipeliner #(
    parameter WIDTH = 1,
    parameter STAGES = 1,
    parameter RST_VAL = 0
) (
    input   wire             clk_i,
    input   wire             rst_i,
    input   wire [WIDTH-1:0] data_d,
    output logic [WIDTH-1:0] data_q
);

    logic [WIDTH-1:0] data_pipe [STAGES:1]; // index-1 array

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            for (int i = 1; i <= STAGES; i++) begin
                data_pipe[i] <= WIDTH'(RST_VAL);
            end
        end else begin
            data_pipe[1] <= data_d;
            for (int i = 2; i <= STAGES; i++) begin
                data_pipe[i] <= data_pipe[i-1];
            end
        end
    end

    assign data_q = data_pipe[STAGES];

endmodule

// instantiation template
/*
    pipeliner #(
        .WIDTH (),
        .STAGES()
    ) img_4 (
        .clk_i,
        .rst_i,
        .data_d(),
        .data_q()
    );
*/

`default_nettype wire
