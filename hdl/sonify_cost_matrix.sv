// Bing-Dong Liu (bingdong)

`timescale 1ns / 1ps
`default_nettype none

module sonify_cost_matrix (
    input  logic        clk_i,
    input  logic        rst_i,
    input  logic        valid_i,
    output logic        ready_o,
    input  logic [15:0] src_id_i,
    input  logic [23:0] src_rgb_i,
    input  logic [15:0] dst_id_i,
    input  logic [23:0] dst_rgb_i,
    input  logic        ready_i,
    output logic        valid_o,
    output logic [4:0]  row_o,
    output logic [4:0]  col_o,
    output logic [18:0] cost_o,
    output logic        last_o
);
    typedef enum logic {
        LOAD_BATCH,
        EMIT_COSTS
    } state_t;
    state_t        state_q;
    logic   [4:0]  load_index_q;
    logic   [4:0]  row_q, col_q;
    logic   [15:0] src_ids_q  [0:31];
    logic   [23:0] src_rgbs_q [0:31];
    logic   [15:0] dst_ids_q  [0:31];
    logic   [23:0] dst_rgbs_q [0:31];
    logic   [8:0]  src_x, dst_x;
    logic   [7:0]  src_y, dst_y;
    assign ready_o = !rst_i && (state_q == LOAD_BATCH);
    assign valid_o = !rst_i && (state_q == EMIT_COSTS);
    assign row_o = row_q;
    assign col_o = col_q;
    assign last_o = valid_o &&
                    (row_q == 31) &&
                    (col_q == 31);

    sonify_id_to_xy src_decoder (
        .pixel_id_i (src_ids_q[row_q]),
        .x_o        (src_x),
        .y_o        (src_y)
    );

    sonify_id_to_xy dst_decoder (
        .pixel_id_i (dst_ids_q[col_q]),
        .x_o        (dst_x),
        .y_o        (dst_y)
    );

    sonify_cost cost_inst (
        .src_rgb_i (src_rgbs_q[row_q]),
        .src_x_i   (src_x),
        .src_y_i   (src_y),
        .dst_rgb_i (dst_rgbs_q[col_q]),
        .dst_x_i   (dst_x),
        .dst_y_i   (dst_y),
        .cost_o    (cost_o)
    );

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            state_q <= LOAD_BATCH;
            load_index_q <= 0;
            row_q <= 0;
            col_q <= 0;
        end else begin
            case (state_q)
                LOAD_BATCH: begin
                    if (valid_i && ready_o) begin
                        src_ids_q[load_index_q] <= src_id_i;
                        src_rgbs_q[load_index_q] <= src_rgb_i;
                        dst_ids_q[load_index_q] <= dst_id_i;
                        dst_rgbs_q[load_index_q] <= dst_rgb_i;
                        if (load_index_q == 31) begin
                            row_q <= 0;
                            col_q <= 0;
                            state_q <= EMIT_COSTS;
                        end else begin
                            load_index_q <= load_index_q + 1;
                        end
                    end
                end
                EMIT_COSTS: begin
                    if (valid_o && ready_i) begin
                        if (col_q == 31) begin
                            if (row_q == 31) begin
                                load_index_q <= 0;
                                state_q <= LOAD_BATCH;
                            end else begin
                                row_q <= row_q + 1;
                                col_q <= 0;
                            end
                        end else begin
                            col_q <= col_q + 1;
                        end
                    end
                end
                default: begin
                    state_q <= LOAD_BATCH;
                    load_index_q <= 0;
                end
            endcase
        end
    end
endmodule

`default_nettype wire