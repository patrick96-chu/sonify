// Bing-Dong Liu (bingdong)

`timescale 1ns / 1ps
`default_nettype none

module sonify_hungarian (
    input  wire         clk_i,
    input  wire         rst_i,
    input  wire         valid_i,
    output logic        ready_o,
    output logic        rd_en_o,
    output logic [4:0]  rd_row_o,
    output logic [1:0]  rd_group_o,
    input  wire         rd_valid_i,
    input  wire  [151:0] rd_cost_i,
    input  wire         ready_i,
    output logic        valid_o,
    output logic [4:0]  row_o,
    output logic [4:0]  col_o,
    output logic        last_o
);
    localparam logic signed [31:0] INF = 32'sh3fff_ffff;
    typedef enum logic [4:0] {
        IDLE,
        INIT_ALL,
        START_ROW,
        CLEAR_ROW,
        VISIT_COL,
        READ_REQ,
        WAIT_COST,
        REDUCE_COST,
        RELAX,
        MIN_PAIR,
        MIN_QUAD,
        MIN_GROUP,
        ADVANCE_SCAN,
        UPDATE_DUAL,
        CHOOSE_COL,
        AUGMENT,
        ROW_DONE,
        EMIT
    } state_t;
    state_t             state_q;
    // internal indices are 1 through 32 and column 0 is the dummy starting column
    logic signed [31:0] u_q         [0:32];
    logic signed [31:0] v_q         [0:7][0:3];
    logic signed [31:0] min_slack_q [0:7][0:3];
    // an owner value of 0 means the column is free
    logic        [5:0]  owner_q     [0:32];
    logic        [5:0]  way_q       [0:7][0:3];
    logic               used_q      [0:7][0:3];
    logic        [5:0]  outer_row_q;
    logic        [5:0]  current_col_q;
    logic        [5:0]  active_row_q;
    logic        [1:0]  scan_group_q;
    logic        [5:0]  best_col_q;
    logic        [5:0]  index_q;
    logic        [5:0]  emit_col_q;
    logic signed [31:0] delta_q;
    logic        [4:0]  index_col, current_index;
    logic signed [31:0] active_u_q;
    logic signed [31:0] lane_v_q     [0:7];
    logic signed [31:0] lane_slack_q [0:7];
    logic               lane_used_q  [0:7];
    logic signed [31:0] reduced_q    [0:7];
    logic signed [31:0] best_cost_q  [0:14];
    logic        [5:0]  best_index_q [0:14];
    assign index_col = 5'(index_q - 1);
    assign current_index = 5'(current_col_q - 1);
    assign ready_o = !rst_i && (state_q == IDLE);
    assign rd_en_o = !rst_i && (state_q == READ_REQ);
    assign rd_row_o = 5'(active_row_q - 1);
    assign rd_group_o = scan_group_q;
    assign valid_o = !rst_i && (state_q == EMIT);
    assign row_o = 5'(owner_q[emit_col_q] - 1);
    assign col_o = 5'(emit_col_q - 1);
    assign last_o = valid_o && (emit_col_q == 32);

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            state_q <= IDLE;
        end else begin
            case (state_q)
                IDLE: begin
                    if (valid_i && ready_o) begin
                        index_q <= 0;
                        outer_row_q <= 1;
                        state_q <= INIT_ALL;
                    end
                end
                INIT_ALL: begin
                    u_q[index_q] <= 0;
                    if (index_q != 0) begin
                        v_q[index_col[2:0]][index_col[4:3]] <= 0;
                    end
                    owner_q[index_q] <= 0;
                    if (index_q == 32) begin
                        state_q <= START_ROW;
                    end else begin
                        index_q <= index_q + 1;
                    end
                end
                START_ROW: begin
                    owner_q[0] <= outer_row_q;
                    current_col_q <= 0;
                    index_q <= 0;
                    state_q <= CLEAR_ROW;
                end
                CLEAR_ROW: begin
                    if (index_q != 0) begin
                        used_q[index_col[2:0]][index_col[4:3]] <= 0;
                        min_slack_q[index_col[2:0]][index_col[4:3]] <= INF;
                        way_q[index_col[2:0]][index_col[4:3]] <= 0;
                    end
                    if (index_q == 32) begin
                        state_q <= VISIT_COL;
                    end else begin
                        index_q <= index_q + 1;
                    end
                end
                VISIT_COL: begin
                    if (current_col_q != 0) begin
                        used_q[current_index[2:0]][current_index[4:3]] <= 1;
                    end
                    active_row_q <= owner_q[current_col_q];
                    delta_q <= INF;
                    best_col_q <= 0;
                    scan_group_q <= 0;
                    state_q <= READ_REQ;
                end
                READ_REQ: begin
                    active_u_q <= u_q[active_row_q];
                    for (integer lane = 0; lane < 8; lane = lane + 1) begin
                        lane_v_q[lane] <= v_q[lane][scan_group_q];
                        lane_slack_q[lane] <= min_slack_q[lane][scan_group_q];
                        lane_used_q[lane] <= used_q[lane][scan_group_q];
                    end
                    state_q <= WAIT_COST;
                end
                WAIT_COST: begin
                    if (rd_valid_i) begin
                        for (integer lane = 0; lane < 8; lane = lane + 1) begin
                            reduced_q[lane] <=
                                $signed({13'd0, rd_cost_i[19*lane +: 19]}) - active_u_q;
                        end
                        state_q <= REDUCE_COST;
                    end
                end
                REDUCE_COST: begin
                    for (integer lane = 0; lane < 8; lane = lane + 1) begin
                        reduced_q[lane] <= reduced_q[lane] - lane_v_q[lane];
                    end
                    state_q <= RELAX;
                end
                RELAX: begin
                    for (integer lane = 0; lane < 8; lane = lane + 1) begin
                        best_index_q[lane] <= {1'b0, scan_group_q, 3'(lane)} + 1;
                        best_cost_q[lane] <= INF;
                        if (!lane_used_q[lane]) begin
                            if (reduced_q[lane] < lane_slack_q[lane]) begin
                                min_slack_q[lane][scan_group_q] <= reduced_q[lane];
                                way_q[lane][scan_group_q] <= current_col_q;
                                best_cost_q[lane] <= reduced_q[lane];
                            end else begin
                                best_cost_q[lane] <= lane_slack_q[lane];
                            end
                        end
                    end
                    state_q <= MIN_PAIR;
                end
                // choose the left lane on ties to preserve column order
                MIN_PAIR: begin
                    for (integer pair = 0; pair < 4; pair = pair + 1) begin
                        if (best_cost_q[2*pair] <= best_cost_q[2*pair+1]) begin
                            best_cost_q[8+pair] <= best_cost_q[2*pair];
                            best_index_q[8+pair] <= best_index_q[2*pair];
                        end else begin
                            best_cost_q[8+pair] <= best_cost_q[2*pair+1];
                            best_index_q[8+pair] <= best_index_q[2*pair+1];
                        end
                    end
                    state_q <= MIN_QUAD;
                end
                MIN_QUAD: begin
                    for (integer pair = 0; pair < 2; pair = pair + 1) begin
                        if (best_cost_q[8+2*pair] <= best_cost_q[9+2*pair]) begin
                            best_cost_q[12+pair] <= best_cost_q[8+2*pair];
                            best_index_q[12+pair] <= best_index_q[8+2*pair];
                        end else begin
                            best_cost_q[12+pair] <= best_cost_q[9+2*pair];
                            best_index_q[12+pair] <= best_index_q[9+2*pair];
                        end
                    end
                    state_q <= MIN_GROUP;
                end
                MIN_GROUP: begin
                    if (best_cost_q[12] <= best_cost_q[13]) begin
                        best_cost_q[14] <= best_cost_q[12];
                        best_index_q[14] <= best_index_q[12];
                    end else begin
                        best_cost_q[14] <= best_cost_q[13];
                        best_index_q[14] <= best_index_q[13];
                    end
                    state_q <= ADVANCE_SCAN;
                end
                ADVANCE_SCAN: begin
                    if (best_cost_q[14] < delta_q) begin
                        delta_q <= best_cost_q[14];
                        best_col_q <= best_index_q[14];
                    end
                    if (scan_group_q == 3) begin
                        index_q <= 0;
                        state_q <= UPDATE_DUAL;
                    end else begin
                        scan_group_q <= scan_group_q + 1;
                        state_q <= READ_REQ;
                    end
                end
                UPDATE_DUAL: begin
                    if (index_q == 0 || used_q[index_col[2:0]][index_col[4:3]]) begin
                        u_q[owner_q[index_q]] <=
                            u_q[owner_q[index_q]] + delta_q;
                        if (index_q != 0) begin
                            v_q[index_col[2:0]][index_col[4:3]] <=
                                v_q[index_col[2:0]][index_col[4:3]] - delta_q;
                        end
                    end else if (index_q != 0) begin
                        min_slack_q[index_col[2:0]][index_col[4:3]] <=
                            min_slack_q[index_col[2:0]][index_col[4:3]] - delta_q;
                    end
                    if (index_q == 32) begin
                        state_q <= CHOOSE_COL;
                    end else begin
                        index_q <= index_q + 1;
                    end
                end
                CHOOSE_COL: begin
                    current_col_q <= best_col_q;
                    if (owner_q[best_col_q] == 0) begin
                        state_q <= AUGMENT;
                    end else begin
                        state_q <= VISIT_COL;
                    end
                end
                AUGMENT: begin
                    owner_q[current_col_q] <=
                        owner_q[way_q[current_index[2:0]][current_index[4:3]]];
                    current_col_q <= way_q[current_index[2:0]][current_index[4:3]];
                    if (way_q[current_index[2:0]][current_index[4:3]] == 0) begin
                        state_q <= ROW_DONE;
                    end
                end
                ROW_DONE: begin
                    if (outer_row_q == 32) begin
                        emit_col_q <= 1;
                        state_q <= EMIT;
                    end else begin
                        outer_row_q <= outer_row_q + 1;
                        state_q <= START_ROW;
                    end
                end
                EMIT: begin
                    if (valid_o && ready_i) begin
                        if (emit_col_q == 32) begin
                            state_q <= IDLE;
                        end else begin
                            emit_col_q <= emit_col_q + 1;
                        end
                    end
                end
                default: begin
                    state_q <= IDLE;
                end
            endcase
        end
    end
endmodule

`default_nettype wire