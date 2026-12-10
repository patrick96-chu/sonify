// Bing-Dong Liu (bingdong)

`timescale 1ns / 1ps
`default_nettype none

module sonify_matrix_store (
    input  wire         clk_i,
    input  wire         rst_i,
    input  wire         valid_i,
    output logic        ready_o,
    input  wire  [15:0] src_id_i,
    input  wire  [23:0] src_rgb_i,
    input  wire  [15:0] dst_id_i,
    input  wire  [23:0] dst_rgb_i,
    output logic        matrix_valid_o,
    input  wire         release_i,
    input  wire         rd_en_i,
    input  wire  [4:0]  rd_row_i,
    input  wire  [1:0]  rd_group_i,
    output logic        rd_valid_o,
    output logic [151:0] rd_cost_o
);
    logic        matrix_full_q;
    logic        batch_ready;
    logic        cost_valid;
    logic        cost_last;
    logic        cost_write;
    logic [4:0]  cost_row;
    logic [4:0]  cost_col;
    logic [18:0] cost_value;
    assign ready_o = batch_ready && !matrix_full_q;
    assign matrix_valid_o = !rst_i && matrix_full_q;
    assign cost_write = cost_valid && !matrix_full_q;

    sonify_cost_matrix generator (
        .clk_i     (clk_i),
        .rst_i     (rst_i),
        .valid_i   (valid_i && !matrix_full_q),
        .ready_o   (batch_ready),
        .src_id_i  (src_id_i),
        .src_rgb_i (src_rgb_i),
        .dst_id_i  (dst_id_i),
        .dst_rgb_i (dst_rgb_i),
        .ready_i   (!matrix_full_q),
        .valid_o   (cost_valid),
        .row_o     (cost_row),
        .col_o     (cost_col),
        .cost_o    (cost_value),
        .last_o    (cost_last)
    );

    sonify_cost_ram storage (
        .clk_i      (clk_i),
        .rst_i      (rst_i),
        .wr_en_i    (cost_write),
        .wr_row_i   (cost_row),
        .wr_col_i   (cost_col),
        .wr_cost_i  (cost_value),
        .rd_en_i    (rd_en_i && matrix_valid_o),
        .rd_row_i   (rd_row_i),
        .rd_group_i (rd_group_i),
        .rd_valid_o (rd_valid_o),
        .rd_cost_o  (rd_cost_o)
    );

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            matrix_full_q <= 1'b0;
        end else begin
            if (matrix_full_q && release_i) begin
                matrix_full_q <= 1'b0;
            end else if (cost_write && cost_last) begin
                matrix_full_q <= 1'b1;
            end
        end
    end
endmodule

`default_nettype wire