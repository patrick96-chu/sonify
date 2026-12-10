// Bing-Dong Liu (bingdong)

`timescale 1ns / 1ps
`default_nettype none

module sonify_cost_matrix (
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
    localparam int COST_STAGES = 4;
    logic          emit_done_q;
    logic   [4:0]  row_pipe_q [COST_STAGES];
    logic   [4:0]  col_pipe_q [COST_STAGES];
    assign ready_o = !rst_i && (state_q == LOAD_BATCH);
    assign row_o = row_pipe_q[COST_STAGES-1];
    assign col_o = col_pipe_q[COST_STAGES-1];
    assign last_o = valid_o &&
                    (row_o == 31) &&
                    (col_o == 31);

    sonify_cost_pipeline cost_inst (
        .clk_i     (clk_i),
        .rst_i     (rst_i),
        .valid_i   ((state_q == EMIT_COSTS) && !emit_done_q),
        .src_id_i  (src_ids_q[row_q]),
        .dst_id_i  (dst_ids_q[col_q]),
        .src_rgb_i (src_rgbs_q[row_q]),
        .dst_rgb_i (dst_rgbs_q[col_q]),
        .valid_o   (valid_o),
        .cost_o    (cost_o)
    );

    always_ff @(posedge clk_i) begin
        row_pipe_q[0] <= row_q;
        col_pipe_q[0] <= col_q;
        for (int i = 1; i < COST_STAGES; i++) begin
            row_pipe_q[i] <= row_pipe_q[i - 1];
            col_pipe_q[i] <= col_pipe_q[i - 1];
        end
    end

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            state_q <= LOAD_BATCH;
            load_index_q <= 0;
            row_q <= 0;
            col_q <= 0;
            emit_done_q <= 0;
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
                            emit_done_q <= 0;
                            state_q <= EMIT_COSTS;
                        end else begin
                            load_index_q <= load_index_q + 1;
                        end
                    end
                end
                EMIT_COSTS: begin
                    if (last_o) begin
                        load_index_q <= 0;
                        state_q <= LOAD_BATCH;
                    end
                    if (!emit_done_q) begin
                        if (col_q == 31) begin
                            if (row_q == 31) begin
                                emit_done_q <= 1;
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
