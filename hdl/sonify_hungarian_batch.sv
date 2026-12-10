// Bing-Dong Liu (bingdong)

`timescale 1ns / 1ps
`default_nettype none

module sonify_hungarian_batch (
    input  wire         clk_i,
    input  wire         rst_i,
    input  wire         valid_i,
    output logic        ready_o,
    input  wire  [15:0] src_id_i,
    input  wire  [23:0] src_rgb_i,
    input  wire  [15:0] dst_id_i,
    input  wire  [23:0] dst_rgb_i,
    input  wire         ready_i,
    output logic        valid_o,
    output logic [15:0] src_id_o,
    output logic [15:0] dst_id_o,
    output logic        last_o
);
    logic [4:0]  load_index_q;
    logic [15:0] src_ids_q [0:31];
    logic [15:0] dst_ids_q [0:31];
    logic        matrix_valid;
    logic        matrix_release;
    logic        rd_en;
    logic [4:0]  rd_row;
    logic [1:0]  rd_group;
    logic        rd_valid;
    logic [151:0] rd_cost;
    logic [4:0]  result_row;
    logic [4:0]  result_col;
    assign src_id_o = src_ids_q[result_row];
    assign dst_id_o = dst_ids_q[result_col];
    assign matrix_release = valid_o && ready_i && last_o;

    sonify_matrix_store matrix_store (
        .clk_i          (clk_i),
        .rst_i          (rst_i),
        .valid_i        (valid_i),
        .ready_o        (ready_o),
        .src_id_i       (src_id_i),
        .src_rgb_i      (src_rgb_i),
        .dst_id_i       (dst_id_i),
        .dst_rgb_i      (dst_rgb_i),
        .matrix_valid_o (matrix_valid),
        .release_i      (matrix_release),
        .rd_en_i        (rd_en),
        .rd_row_i       (rd_row),
        .rd_group_i     (rd_group),
        .rd_valid_o     (rd_valid),
        .rd_cost_o      (rd_cost)
    );

    sonify_hungarian solver (
        .clk_i      (clk_i),
        .rst_i      (rst_i),
        .valid_i    (matrix_valid),
        .ready_o    (),
        .rd_en_o    (rd_en),
        .rd_row_o   (rd_row),
        .rd_group_o (rd_group),
        .rd_valid_i (rd_valid),
        .rd_cost_i  (rd_cost),
        .ready_i    (ready_i),
        .valid_o    (valid_o),
        .row_o      (result_row),
        .col_o      (result_col),
        .last_o     (last_o)
    );

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            load_index_q <= 0;
        end else if (valid_i && ready_o) begin
            src_ids_q[load_index_q] <= src_id_i;
            dst_ids_q[load_index_q] <= dst_id_i;
            if (load_index_q == 31) begin
                load_index_q <= 0;
            end else begin
                load_index_q <= load_index_q + 1;
            end
        end
    end
endmodule

`default_nettype wire