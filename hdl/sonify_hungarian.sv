// Bing-Dong Liu (bingdong)

`timescale 1ns / 1ps
`default_nettype none

module sonify_hungarian (
    input  logic        clk_i,
    input  logic        rst_i,
    input  logic        valid_i,
    output logic        ready_o,
    output logic        rd_en_o,
    output logic [4:0]  rd_row_o,
    output logic [4:0]  rd_col_o,
    input  logic        rd_valid_i,
    input  logic [18:0] rd_cost_i,
    input  logic        ready_i,
    output logic        valid_o,
    output logic [4:0]  row_o,
    output logic [4:0]  col_o,
    output logic        last_o
);
    localparam logic signed [31:0] INF = 32'sh3fff_ffff;
    typedef enum logic [3:0] {
        IDLE,
        INIT_ALL,
        START_ROW,
        CLEAR_ROW,
        VISIT_COL,
        SCAN_COL,
        READ_REQ,
        WAIT_COST,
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
    logic signed [31:0] v_q         [0:32];
    logic signed [31:0] min_slack_q [0:32];
    // an owner value of 0 means the column is free
    logic        [5:0]  owner_q     [0:32];
    logic        [5:0]  way_q       [0:32];
    logic               used_q      [0:32];
    logic        [5:0]  outer_row_q;
    logic        [5:0]  current_col_q;
    logic        [5:0]  active_row_q;
    logic        [5:0]  scan_col_q;
    logic        [5:0]  best_col_q;
    logic        [5:0]  index_q;
    logic        [5:0]  emit_col_q;
    logic signed [31:0] delta_q;
    logic signed [31:0] reduced_cost;
    logic signed [31:0] candidate_slack;
    assign reduced_cost =
        $signed({13'd0, rd_cost_i})
        - u_q[active_row_q]
        - v_q[scan_col_q];
    assign candidate_slack =
        (reduced_cost < min_slack_q[scan_col_q])
        ? reduced_cost
        : min_slack_q[scan_col_q];
    assign ready_o = !rst_i && (state_q == IDLE);
    assign rd_en_o = !rst_i && (state_q == READ_REQ);
    assign rd_row_o = active_row_q - 1;
    assign rd_col_o = scan_col_q - 1;
    assign valid_o = !rst_i && (state_q == EMIT);
    assign row_o = owner_q[emit_col_q] - 1;
    assign col_o = emit_col_q - 1;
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
                    v_q[index_q] <= 0;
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
                    used_q[index_q] <= 1'b0;
                    min_slack_q[index_q] <= INF;
                    way_q[index_q] <= 0;
                    if (index_q == 32) begin
                        state_q <= VISIT_COL;
                    end else begin
                        index_q <= index_q + 1;
                    end
                end
                VISIT_COL: begin
                    used_q[current_col_q] <= 1'b1;
                    active_row_q <= owner_q[current_col_q];
                    delta_q <= INF;
                    best_col_q <= 0;
                    scan_col_q <= 1;
                    state_q <= SCAN_COL;
                end
                SCAN_COL: begin
                    if (used_q[scan_col_q]) begin
                        state_q <= ADVANCE_SCAN;
                    end else begin
                        state_q <= READ_REQ;
                    end
                end
                READ_REQ: begin
                    state_q <= WAIT_COST;
                end
                WAIT_COST: begin
                    if (rd_valid_i) begin
                        if (reduced_cost < min_slack_q[scan_col_q]) begin
                            min_slack_q[scan_col_q] <= reduced_cost;
                            way_q[scan_col_q] <= current_col_q;
                        end
                        if (candidate_slack < delta_q) begin
                            delta_q <= candidate_slack;
                            best_col_q <= scan_col_q;
                        end
                        state_q <= ADVANCE_SCAN;
                    end
                end
                ADVANCE_SCAN: begin
                    if (scan_col_q == 32) begin
                        index_q <= 0;
                        state_q <= UPDATE_DUAL;
                    end else begin
                        scan_col_q <= scan_col_q + 1;
                        state_q <= SCAN_COL;
                    end
                end
                UPDATE_DUAL: begin
                    if (used_q[index_q]) begin
                        u_q[owner_q[index_q]] <=
                            u_q[owner_q[index_q]] + delta_q;
                        v_q[index_q] <= v_q[index_q] - delta_q;
                    end else if (index_q != 0) begin
                        min_slack_q[index_q] <=
                            min_slack_q[index_q] - delta_q;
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
                        owner_q[way_q[current_col_q]];
                    current_col_q <= way_q[current_col_q];
                    if (way_q[current_col_q] == 0) begin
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