// Bing-Dong Liu (bingdong)

`timescale 1ns / 1ps
`default_nettype none

module sonify_swap_evaluator (
    input  wire         clk_i,
    input  wire         rst_i,
    input  wire         valid_i,
    output logic        ready_o,
    input  wire  [15:0] id_a_i,
    input  wire  [15:0] id_b_i,
    input  wire  [15:0] id_pa_i,
    input  wire  [15:0] id_pb_i,
    input  wire  [23:0] rgb_a_i,
    input  wire  [23:0] rgb_b_i,
    input  wire  [23:0] rgb_pa_i,
    input  wire  [23:0] rgb_pb_i,
    input  wire         ready_i,
    output logic        valid_o,
    output logic        swap_o
);
    typedef enum logic [2:0] {
        IDLE,
        COST_A_PA,
        COST_B_PB,
        COST_A_PB,
        COST_B_PA,
        DRAIN,
        RESULT
    } state_t;
    state_t        state_q;
    logic   [15:0] id_a_q, id_b_q, id_pa_q, id_pb_q;
    logic   [23:0] rgb_a_q, rgb_b_q, rgb_pa_q, rgb_pb_q;
    logic   [18:0] cost_a_pa_q, cost_b_pb_q;
    logic   [18:0] cost_a_pb_q, cost_b_pa_q;
    logic          use_b, use_pb;
    logic   [15:0] src_id, dst_id;
    logic   [23:0] src_rgb, dst_rgb;
    logic          cost_valid, cost_request;
    logic   [1:0]  reply_q;
    logic   [18:0] current_cost;
    assign use_b = (state_q == COST_B_PB) ||
                   (state_q == COST_B_PA);
    assign use_pb = (state_q == COST_B_PB) ||
                    (state_q == COST_A_PB);
    assign src_id = use_b ? id_b_q : id_a_q;
    assign src_rgb = use_b ? rgb_b_q : rgb_a_q;
    assign dst_id = use_pb ? id_pb_q : id_pa_q;
    assign dst_rgb = use_pb ? rgb_pb_q : rgb_pa_q;

    assign cost_request = !rst_i && state_q != IDLE && state_q != DRAIN && state_q != RESULT;

    sonify_cost_pipeline cost_inst (
        .clk_i(clk_i), .rst_i(rst_i), .valid_i(cost_request),
        .src_id_i(src_id), .dst_id_i(dst_id), .src_rgb_i(src_rgb), .dst_rgb_i(dst_rgb),
        .valid_o(cost_valid), .cost_o(current_cost)
    );

    sonify_swap_decision decision_inst (
        .cost_a_pa_i (cost_a_pa_q),
        .cost_b_pb_i (cost_b_pb_q),
        .cost_a_pb_i (cost_a_pb_q),
        .cost_b_pa_i (cost_b_pa_q),
        .swap_o      (swap_o)
    );
    assign ready_o = !rst_i && (state_q == IDLE);
    assign valid_o = !rst_i && (state_q == RESULT);

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            state_q <= IDLE;
            reply_q <= 0;
        end else begin
            if (cost_valid) begin
                case (reply_q)
                    0: cost_a_pa_q <= current_cost;
                    1: cost_b_pb_q <= current_cost;
                    2: cost_a_pb_q <= current_cost;
                    3: begin
                        cost_b_pa_q <= current_cost;
                        state_q <= RESULT;
                    end
                endcase
                reply_q <= reply_q + 1;
            end
            case (state_q)
                IDLE: begin
                    if (valid_i && ready_o) begin
                        id_a_q <= id_a_i;
                        id_b_q <= id_b_i;
                        id_pa_q <= id_pa_i;
                        id_pb_q <= id_pb_i;
                        rgb_a_q <= rgb_a_i;
                        rgb_b_q <= rgb_b_i;
                        rgb_pa_q <= rgb_pa_i;
                        rgb_pb_q <= rgb_pb_i;
                        reply_q <= 0;
                        state_q <= COST_A_PA;
                    end
                end
                COST_A_PA: state_q <= COST_B_PB;
                COST_B_PB: state_q <= COST_A_PB;
                COST_A_PB: state_q <= COST_B_PA;
                COST_B_PA: state_q <= DRAIN;
                DRAIN: begin end
                RESULT: begin
                    if (valid_o && ready_i) begin
                        state_q <= IDLE;
                    end
                end
                default: state_q <= IDLE;
            endcase
        end
    end
endmodule

`default_nettype wire