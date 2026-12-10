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
    input  wire  [1:0]  rd_group_i,
    output logic        rd_valid_o,
    output logic [151:0] rd_cost_o
);
    logic [6:0] wr_addr, rd_addr;
    assign wr_addr = {wr_row_i, wr_col_i[4:3]};
    assign rd_addr = {rd_row_i, rd_group_i};

    // group by 8
    for (genvar lane = 0; lane < 8; lane = lane + 1) begin : banks
        logic [18:0] costs_q [0:127];

        always_ff @(posedge clk_i) begin
            if (!rst_i) begin
                if (wr_en_i && wr_col_i[2:0] == 3'(lane)) begin
                    costs_q[wr_addr] <= wr_cost_i;
                end
                if (rd_en_i) begin
                    rd_cost_o[19*lane +: 19] <= costs_q[rd_addr];
                end
            end
        end
    end

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            rd_valid_o <= 0;
        end else begin
            rd_valid_o <= rd_en_i;
        end
    end
endmodule

`default_nettype wire