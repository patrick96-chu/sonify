// Bing-Dong Liu (bingdong)

`timescale 1ns / 1ps
`default_nettype none

module sonify_cost_ram (
    input  wire         clk_i,
    input  wire         rst_i,
    input  wire         wr_en_i,
    input  wire  [4:0]  wr_row_i,
    input  wire  [4:0]  wr_col_i,
    input  wire  [18:0] wr_cost_i,
    input  wire         rd_en_i,
    input  wire  [4:0]  rd_row_i,
    input  wire  [4:0]  rd_col_i,
    output logic        rd_valid_o,
    output logic [18:0] rd_cost_o
);
    logic [18:0] costs_q [0:1023];
    logic [9:0]  wr_addr;
    logic [9:0]  rd_addr;
    assign wr_addr = {wr_row_i, wr_col_i};
    assign rd_addr = {rd_row_i, rd_col_i};

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            rd_valid_o <= 1'b0;
        end else begin
            rd_valid_o <= rd_en_i;
            if (wr_en_i) begin
                costs_q[wr_addr] <= wr_cost_i;
            end
            if (rd_en_i) begin
                rd_cost_o <= costs_q[rd_addr];
            end
        end
    end
endmodule

`default_nettype wire