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
    localparam logic signed [21:0] INF = 22'sh1f_ffff;
    typedef enum logic [4:0] {
        IDLE,
        INIT_ALL,
        START_ROW,
        CLEAR_ROW,
        VISIT_COL,
        READ_REQ,
        WAIT_COST,
        SUBTRACT_U,
        REDUCE_COST,
        CHECK_SLACK,
        RELAX,
        MIN_PAIR,
        MIN_QUAD,
        MIN_GROUP,
        ADVANCE_SCAN,
        UPDATE_DUAL,
        DRAIN_DUAL,
        CHOOSE_COL,
        CHECK_COL,
        AUGMENT,
        READ_OWNER,
        WRITE_OWNER,
        ROW_DONE,
        LOAD_RESULT,
        EMIT
    } state_t;
    logic [24:0] state_q;
    // internal indices are 1 through 32 and column 0 is the dummy starting column
    logic signed [21:0] u_q         [0:32];
    logic signed [21:0] v_q         [0:7][0:3];
    logic signed [21:0] min_slack_q [0:7][0:3];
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
    logic        [5:0]  augment_col_q, augment_owner_q;
    logic               column_free_q;
    logic        [7:0]  init_v_q;
    logic        [3:0]  clear_group_q;
    logic signed [21:0] delta_q;
    logic        [4:0]  index_col, current_index;
    logic signed [21:0] active_u_q;
    logic signed [21:0] lane_v_q     [0:7];
    logic signed [21:0] lane_slack_q [0:7];
    logic               lane_used_q  [0:7];
    logic               lane_improve_q [0:7];
    logic        [3:0]  lane_write_q [0:7];
    logic        [18:0] lane_cost_q  [0:7];
    logic signed [21:0] reduced_q    [0:7];
    logic signed [21:0] best_cost_q  [0:14];
    logic        [5:0]  best_index_q [0:14];
    logic               dual_valid_q [0:2];
    logic               dual_used_q  [0:2];
    logic               dual_zero_q  [0:2];
    logic               dual_last_q  [0:2];
    logic        [4:0]  dual_col_q   [0:1];
    logic       [31:0]  dual_v_write_q, dual_slack_write_q;
    logic        [5:0]  dual_owner_q [0:2];
    logic signed [21:0] dual_u_q     [1:2];
    logic signed [21:0] dual_v_q     [0:2];
    logic signed [21:0] dual_slack_q [0:2];
    assign index_col = 5'(index_q - 1);
    assign current_index = 5'(current_col_q - 1);
    assign rd_row_o = 5'(active_row_q - 1);
    assign rd_group_o = scan_group_q;

    always_ff @(posedge clk_i) begin
        rd_en_o <= 0;
        dual_v_write_q <= 0;
        dual_slack_write_q <= 0;
        dual_valid_q[0] <= state_q[UPDATE_DUAL];
        dual_valid_q[1] <= dual_valid_q[0];
        dual_valid_q[2] <= dual_valid_q[1];
        if (state_q[UPDATE_DUAL]) begin
            dual_owner_q[0] <= owner_q[index_q];
            dual_used_q[0] <= index_q == 0 || used_q[index_col[2:0]][index_col[4:3]];
            dual_zero_q[0] <= index_q == 0;
            dual_last_q[0] <= index_q == 32;
            dual_col_q[0] <= index_col;
            dual_v_q[0] <= v_q[index_col[2:0]][index_col[4:3]];
            dual_slack_q[0] <= min_slack_q[index_col[2:0]][index_col[4:3]];
        end
        for (integer s = 1; s < 3; s = s + 1) begin
            if (dual_valid_q[s-1]) begin
                dual_owner_q[s] <= dual_owner_q[s-1];
                dual_used_q[s] <= dual_used_q[s-1];
                dual_zero_q[s] <= dual_zero_q[s-1];
                dual_last_q[s] <= dual_last_q[s-1];
            end
        end
        if (dual_valid_q[0]) begin
            dual_col_q[1] <= dual_col_q[0];
            dual_u_q[1] <= u_q[dual_owner_q[0]];
            dual_v_q[1] <= dual_v_q[0] - delta_q;
            dual_slack_q[1] <= dual_slack_q[0] - delta_q;
        end
        if (dual_valid_q[1]) begin
            dual_v_write_q <= (dual_used_q[1] && !dual_zero_q[1]) ? (32'b1 << dual_col_q[1]) : 0;
            dual_slack_write_q <= (!dual_used_q[1] && !dual_zero_q[1]) ? (32'b1 << dual_col_q[1]) : 0;
            dual_u_q[2] <= dual_u_q[1] + delta_q;
            dual_v_q[2] <= dual_v_q[1];
            dual_slack_q[2] <= dual_slack_q[1];
        end
        unique case (1'b1)
            state_q[IDLE]: begin
                ready_o <= 1;
                if (valid_i && ready_o) begin
                    ready_o <= 0;
                    init_v_q <= 1;
                    index_q <= 0;
                    outer_row_q <= 1;
                    state_q <= 25'b1 << INIT_ALL;
                end
            end
            state_q[INIT_ALL]: begin
                u_q[index_q] <= 0;
                init_v_q <= {init_v_q[6:0], 1'b0};
                for (integer lane = 0; lane < 8; lane = lane + 1) begin
                    if (init_v_q[lane]) begin
                        for (integer group_id = 0; group_id < 4; group_id = group_id + 1) begin
                            v_q[lane][group_id] <= 0;
                        end
                    end
                end
                owner_q[index_q] <= 0;
                if (index_q == 32) begin
                    state_q <= 25'b1 << START_ROW;
                end else begin
                    index_q <= index_q + 1;
                end
            end
            state_q[START_ROW]: begin
                owner_q[0] <= outer_row_q;
                current_col_q <= 0;
                clear_group_q <= 1;
                state_q <= 25'b1 << CLEAR_ROW;
            end
            state_q[CLEAR_ROW]: begin
                clear_group_q <= {clear_group_q[2:0], 1'b0};
                for (integer lane = 0; lane < 8; lane = lane + 1) begin
                    for (integer group_id = 0; group_id < 4; group_id = group_id + 1) begin
                        if (clear_group_q[group_id]) begin
                            used_q[lane][group_id] <= 0;
                            min_slack_q[lane][group_id] <= INF;
                            way_q[lane][group_id] <= 0;
                        end
                    end
                end
                if (clear_group_q[3]) begin
                    state_q <= 25'b1 << VISIT_COL;
                end
            end
            state_q[VISIT_COL]: begin
                if (current_col_q != 0) begin
                    used_q[current_index[2:0]][current_index[4:3]] <= 1;
                end
                active_row_q <= owner_q[current_col_q];
                delta_q <= INF;
                best_col_q <= 0;
                scan_group_q <= 0;
                rd_en_o <= 1;
                state_q <= 25'b1 << READ_REQ;
            end
            state_q[READ_REQ]: begin
                active_u_q <= u_q[active_row_q];
                for (integer lane = 0; lane < 8; lane = lane + 1) begin
                    lane_v_q[lane] <= v_q[lane][scan_group_q];
                    lane_slack_q[lane] <= min_slack_q[lane][scan_group_q];
                    lane_used_q[lane] <= used_q[lane][scan_group_q];
                end
                state_q <= 25'b1 << WAIT_COST;
            end
            state_q[WAIT_COST]: begin
                if (rd_valid_i) begin
                    for (integer lane = 0; lane < 8; lane = lane + 1) begin
                        lane_cost_q[lane] <= rd_cost_i[19*lane +: 19];
                    end
                    state_q <= 25'b1 << SUBTRACT_U;
                end
            end
            state_q[SUBTRACT_U]: begin
                for (integer lane = 0; lane < 8; lane = lane + 1) begin
                    reduced_q[lane] <= $signed({3'b0, lane_cost_q[lane]}) - active_u_q;
                end
                state_q <= 25'b1 << REDUCE_COST;
            end
            state_q[REDUCE_COST]: begin
                for (integer lane = 0; lane < 8; lane = lane + 1) begin
                    reduced_q[lane] <= reduced_q[lane] - lane_v_q[lane];
                end
                state_q <= 25'b1 << CHECK_SLACK;
            end
            state_q[CHECK_SLACK]: begin
                for (integer lane = 0; lane < 8; lane = lane + 1) begin
                    lane_improve_q[lane] <= reduced_q[lane] < lane_slack_q[lane];
                    lane_write_q[lane] <= (!lane_used_q[lane] &&
                        reduced_q[lane] < lane_slack_q[lane]) ? (4'b1 << scan_group_q) : 0;
                end
                state_q <= 25'b1 << RELAX;
            end
            state_q[RELAX]: begin
                for (integer lane = 0; lane < 8; lane = lane + 1) begin
                    for (integer group_id = 0; group_id < 4; group_id = group_id + 1) begin
                        if (lane_write_q[lane][group_id]) begin
                            min_slack_q[lane][group_id] <= reduced_q[lane];
                            way_q[lane][group_id] <= current_col_q;
                        end
                    end
                    best_index_q[lane] <= {1'b0, scan_group_q, 3'(lane)} + 1;
                    best_cost_q[lane] <= INF;
                    if (!lane_used_q[lane]) begin
                        if (lane_improve_q[lane]) begin
                            best_cost_q[lane] <= reduced_q[lane];
                        end else begin
                            best_cost_q[lane] <= lane_slack_q[lane];
                        end
                    end
                end
                state_q <= 25'b1 << MIN_PAIR;
            end
            // choose the left lane on ties to preserve column order
            state_q[MIN_PAIR]: begin
                for (integer pair = 0; pair < 4; pair = pair + 1) begin
                    if (best_cost_q[2*pair] <= best_cost_q[2*pair+1]) begin
                        best_cost_q[8+pair] <= best_cost_q[2*pair];
                        best_index_q[8+pair] <= best_index_q[2*pair];
                    end else begin
                        best_cost_q[8+pair] <= best_cost_q[2*pair+1];
                        best_index_q[8+pair] <= best_index_q[2*pair+1];
                    end
                end
                state_q <= 25'b1 << MIN_QUAD;
            end
            state_q[MIN_QUAD]: begin
                for (integer pair = 0; pair < 2; pair = pair + 1) begin
                    if (best_cost_q[8+2*pair] <= best_cost_q[9+2*pair]) begin
                        best_cost_q[12+pair] <= best_cost_q[8+2*pair];
                        best_index_q[12+pair] <= best_index_q[8+2*pair];
                    end else begin
                        best_cost_q[12+pair] <= best_cost_q[9+2*pair];
                        best_index_q[12+pair] <= best_index_q[9+2*pair];
                    end
                end
                state_q <= 25'b1 << MIN_GROUP;
            end
            state_q[MIN_GROUP]: begin
                if (best_cost_q[12] <= best_cost_q[13]) begin
                    best_cost_q[14] <= best_cost_q[12];
                    best_index_q[14] <= best_index_q[12];
                end else begin
                    best_cost_q[14] <= best_cost_q[13];
                    best_index_q[14] <= best_index_q[13];
                end
                state_q <= 25'b1 << ADVANCE_SCAN;
            end
            state_q[ADVANCE_SCAN]: begin
                if (best_cost_q[14] < delta_q) begin
                    delta_q <= best_cost_q[14];
                    best_col_q <= best_index_q[14];
                end
                if (scan_group_q == 3) begin
                    index_q <= 0;
                    state_q <= 25'b1 << UPDATE_DUAL;
                end else begin
                    scan_group_q <= scan_group_q + 1;
                    rd_en_o <= 1;
                    state_q <= 25'b1 << READ_REQ;
                end
            end
            state_q[UPDATE_DUAL], state_q[DRAIN_DUAL]: begin
                if (dual_valid_q[2] && dual_used_q[2]) begin
                    u_q[dual_owner_q[2]] <= dual_u_q[2];
                end
                for (integer lane = 0; lane < 8; lane = lane + 1) begin
                    for (integer group_id = 0; group_id < 4; group_id = group_id + 1) begin
                        if (dual_v_write_q[8*group_id+lane]) begin
                            v_q[lane][group_id] <= dual_v_q[2];
                        end
                        if (dual_slack_write_q[8*group_id+lane]) begin
                            min_slack_q[lane][group_id] <= dual_slack_q[2];
                        end
                    end
                end
                if (state_q[UPDATE_DUAL]) begin
                    if (index_q == 32) begin
                        state_q <= 25'b1 << DRAIN_DUAL;
                    end else begin
                        index_q <= index_q + 1;
                    end
                end else if (dual_valid_q[2] && dual_last_q[2]) begin
                    state_q <= 25'b1 << CHOOSE_COL;
                end
            end
            state_q[CHOOSE_COL]: begin
                current_col_q <= best_col_q;
                column_free_q <= owner_q[best_col_q] == 0;
                state_q <= 25'b1 << CHECK_COL;
            end
            state_q[CHECK_COL]: begin
                if (column_free_q) begin
                    state_q <= 25'b1 << AUGMENT;
                end else begin
                    state_q <= 25'b1 << VISIT_COL;
                end
            end
            state_q[AUGMENT]: begin
                augment_col_q <= way_q[current_index[2:0]][current_index[4:3]];
                state_q <= 25'b1 << READ_OWNER;
            end
            state_q[READ_OWNER]: begin
                augment_owner_q <= owner_q[augment_col_q];
                state_q <= 25'b1 << WRITE_OWNER;
            end
            state_q[WRITE_OWNER]: begin
                owner_q[current_col_q] <= augment_owner_q;
                current_col_q <= augment_col_q;
                if (augment_col_q == 0) begin
                    state_q <= 25'b1 << ROW_DONE;
                end else begin
                    state_q <= 25'b1 << AUGMENT;
                end
            end
            state_q[ROW_DONE]: begin
                if (outer_row_q == 32) begin
                    emit_col_q <= 1;
                    state_q <= 25'b1 << LOAD_RESULT;
                end else begin
                    outer_row_q <= outer_row_q + 1;
                    state_q <= 25'b1 << START_ROW;
                end
            end
            state_q[LOAD_RESULT]: begin
                valid_o <= 1;
                last_o <= emit_col_q == 32;
                row_o <= 5'(owner_q[emit_col_q] - 1);
                col_o <= 5'(emit_col_q - 1);
                state_q <= 25'b1 << EMIT;
            end
            state_q[EMIT]: begin
                if (valid_o && ready_i) begin
                    valid_o <= 0;
                    last_o <= 0;
                    if (emit_col_q == 32) begin
                        ready_o <= 1;
                        state_q <= 25'b1 << IDLE;
                    end else begin
                        emit_col_q <= emit_col_q + 1;
                        state_q <= 25'b1 << LOAD_RESULT;
                    end
                end
            end
            default: begin
                state_q <= 25'b1 << IDLE;
                ready_o <= 0;
                valid_o <= 0;
                last_o <= 0;
            end
        endcase
        if (rst_i) begin
            dual_v_write_q <= 0;
            dual_slack_write_q <= 0;
            state_q <= 25'b1 << IDLE;
            ready_o <= 0;
            valid_o <= 0;
            last_o <= 0;
            rd_en_o <= 0;
            for (integer s = 0; s < 3; s = s+1) begin
                dual_valid_q[s] <= 0;
            end
        end
    end
endmodule

`default_nettype wire
