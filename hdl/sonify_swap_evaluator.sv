// Bing-Dong Liu (bingdong)

`timescale 1ns / 1ps
`default_nettype none

module sonify_swap_evaluator (
    input  logic        clk_i,
    input  logic        rst_i,
    input  logic        valid_i,
    output logic        ready_o,
    input  logic [15:0] id_a_i,
    input  logic [15:0] id_b_i,
    input  logic [15:0] id_pa_i,
    input  logic [15:0] id_pb_i,
    input  logic [23:0] rgb_a_i,
    input  logic [23:0] rgb_b_i,
    input  logic [23:0] rgb_pa_i,
    input  logic [23:0] rgb_pb_i,
    input  logic        ready_i,
    output logic        valid_o,
    output logic        swap_o
);
    typedef enum logic [2:0] {
        IDLE,
        COST_A_PA,
        COST_B_PB,
        COST_A_PB,
        COST_B_PA,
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
    logic   [8:0]  src_x, dst_x;
    logic   [7:0]  src_y, dst_y;
    logic   [18:0] current_cost;
    assign use_b = (state_q == COST_B_PB) ||
                   (state_q == COST_B_PA);
    assign use_pb = (state_q == COST_B_PB) ||
                    (state_q == COST_A_PB);
    assign src_id = use_b ? id_b_q : id_a_q;
    assign src_rgb = use_b ? rgb_b_q : rgb_a_q;
    assign dst_id = use_pb ? id_pb_q : id_pa_q;
    assign dst_rgb = use_pb ? rgb_pb_q : rgb_pa_q;

    sonify_id_to_xy src_decoder (
        .pixel_id_i (src_id),
        .x_o        (src_x),
        .y_o        (src_y)
    );

    sonify_id_to_xy dst_decoder (
        .pixel_id_i (dst_id),
        .x_o        (dst_x),
        .y_o        (dst_y)
    );

    sonify_cost cost_inst (
        .src_rgb_i (src_rgb),
        .src_x_i   (src_x),
        .src_y_i   (src_y),
        .dst_rgb_i (dst_rgb),
        .dst_x_i   (dst_x),
        .dst_y_i   (dst_y),
        .cost_o    (current_cost)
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
        end else begin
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
                        state_q <= COST_A_PA;
                    end
                end
                COST_A_PA: begin
                    cost_a_pa_q <= current_cost;
                    state_q <= COST_B_PB;
                end
                COST_B_PB: begin
                    cost_b_pb_q <= current_cost;
                    state_q <= COST_A_PB;
                end
                COST_A_PB: begin
                    cost_a_pb_q <= current_cost;
                    state_q <= COST_B_PA;
                end
                COST_B_PA: begin
                    cost_b_pa_q <= current_cost;
                    state_q <= RESULT;
                end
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