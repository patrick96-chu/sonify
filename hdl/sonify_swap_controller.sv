// Bing-Dong Liu (bingdong)

`timescale 1ns / 1ps
`default_nettype none

module sonify_swap_controller (
    input  wire         clk_i,
    input  wire         rst_i,
    input  wire         valid_i,
    output logic        ready_o,
    input  wire         ready_i,
    output logic        valid_o,
    output logic        swapped_o,
    // each read or write gets one response and only one request is outstanding
    output logic        mem_req_valid_o,
    input  wire         mem_req_ready_i,
    output logic        mem_write_o,
    output logic [1:0]  mem_kind_o,
    output logic [15:0] mem_index_o,
    output logic [23:0] mem_wdata_o,
    input  wire         mem_rsp_valid_i,
    output logic        mem_rsp_ready_o,
    input  wire  [23:0] mem_rdata_i
);
    localparam logic [1:0] MEM_PERM   = 0;
    localparam logic [1:0] MEM_SOURCE = 1;
    localparam logic [1:0] MEM_TARGET = 2;
    typedef enum logic [3:0] {
        IDLE,
        GET_PAIR,
        READ_REQ,
        READ_WAIT,
        EVAL_REQ,
        EVAL_WAIT,
        WRITE_REQ,
        WRITE_WAIT,
        RESULT
    } state_t;
    state_t        state_q;
    logic   [15:0] id_a_q, id_b_q, id_pa_q, id_pb_q;
    logic   [23:0] rgb_a_q, rgb_b_q, rgb_pa_q, rgb_pb_q;
    logic   [2:0]  read_step_q;
    logic          write_second_q;
    logic          swapped_q;
    logic          pair_valid, pair_ready;
    logic   [15:0] pair_a, pair_b;
    assign ready_o = !rst_i && (state_q == IDLE);
    assign valid_o = !rst_i && (state_q == RESULT);
    assign swapped_o = swapped_q;
    assign pair_ready = !rst_i && (state_q == GET_PAIR);
    assign mem_req_valid_o = !rst_i &&
                            ((state_q == READ_REQ) ||
                             (state_q == WRITE_REQ));
    assign mem_rsp_ready_o = !rst_i &&
                            ((state_q == READ_WAIT) ||
                             (state_q == WRITE_WAIT));

    sonify_pair_sampler pair_sampler_inst (
        .clk_i   (clk_i),
        .rst_i   (rst_i),
        .ready_i (pair_ready),
        .valid_o (pair_valid),
        .id_a_o  (pair_a),
        .id_b_o  (pair_b)
    );

    always_comb begin
        mem_write_o = 1'b0;
        mem_kind_o = MEM_PERM;
        mem_index_o = id_a_q;
        mem_wdata_o = 0;
        if (state_q == WRITE_REQ) begin
            mem_write_o = 1'b1;
            mem_index_o = write_second_q ? id_b_q : id_a_q;
            mem_wdata_o = {
                8'd0,
                (write_second_q ? id_pa_q : id_pb_q)
            };
        end else begin
            case (read_step_q)
                0: mem_index_o = id_a_q;
                1: mem_index_o = id_b_q;
                2: begin
                    mem_kind_o = MEM_SOURCE;
                    mem_index_o = id_a_q;
                end
                3: begin
                    mem_kind_o = MEM_SOURCE;
                    mem_index_o = id_b_q;
                end
                4: begin
                    mem_kind_o = MEM_TARGET;
                    mem_index_o = id_pa_q;
                end
                5: begin
                    mem_kind_o = MEM_TARGET;
                    mem_index_o = id_pb_q;
                end
                default: begin end
            endcase
        end
    end
    logic          eval_req_valid, eval_req_ready;
    logic          eval_rsp_valid, eval_rsp_ready;
    logic          eval_swap;
    assign eval_req_valid = !rst_i && (state_q == EVAL_REQ);
    assign eval_rsp_ready = !rst_i && (state_q == EVAL_WAIT);

    sonify_swap_evaluator evaluator_inst (
        .clk_i    (clk_i),
        .rst_i    (rst_i),
        .valid_i  (eval_req_valid),
        .ready_o  (eval_req_ready),
        .id_a_i   (id_a_q),
        .id_b_i   (id_b_q),
        .id_pa_i  (id_pa_q),
        .id_pb_i  (id_pb_q),
        .rgb_a_i  (rgb_a_q),
        .rgb_b_i  (rgb_b_q),
        .rgb_pa_i (rgb_pa_q),
        .rgb_pb_i (rgb_pb_q),
        .ready_i  (eval_rsp_ready),
        .valid_o  (eval_rsp_valid),
        .swap_o   (eval_swap)
    );

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            state_q <= IDLE;
            read_step_q <= 0;
            write_second_q <= 1'b0;
            swapped_q <= 1'b0;
        end else begin
            case (state_q)
                IDLE: begin
                    if (valid_i && ready_o) begin
                        state_q <= GET_PAIR;
                    end
                end
                GET_PAIR: begin
                    if (pair_valid && pair_ready) begin
                        id_a_q <= pair_a;
                        id_b_q <= pair_b;
                        read_step_q <= 0;
                        state_q <= READ_REQ;
                    end
                end
                READ_REQ: begin
                    if (mem_req_valid_o && mem_req_ready_i) begin
                        state_q <= READ_WAIT;
                    end
                end
                READ_WAIT: begin
                    if (mem_rsp_valid_i && mem_rsp_ready_o) begin
                        case (read_step_q)
                            0: id_pa_q <= mem_rdata_i[15:0];
                            1: id_pb_q <= mem_rdata_i[15:0];
                            2: rgb_a_q <= mem_rdata_i;
                            3: rgb_b_q <= mem_rdata_i;
                            4: rgb_pa_q <= mem_rdata_i;
                            5: rgb_pb_q <= mem_rdata_i;
                            default: begin end
                        endcase
                        if (read_step_q == 5) begin
                            state_q <= EVAL_REQ;
                        end else begin
                            read_step_q <= read_step_q + 1;
                            state_q <= READ_REQ;
                        end
                    end
                end
                EVAL_REQ: begin
                    if (eval_req_valid && eval_req_ready) begin
                        state_q <= EVAL_WAIT;
                    end
                end
                EVAL_WAIT: begin
                    if (eval_rsp_valid && eval_rsp_ready) begin
                        swapped_q <= eval_swap;
                        if (eval_swap) begin
                            write_second_q <= 1'b0;
                            state_q <= WRITE_REQ;
                        end else begin
                            state_q <= RESULT;
                        end
                    end
                end
                WRITE_REQ: begin
                    if (mem_req_valid_o && mem_req_ready_i) begin
                        state_q <= WRITE_WAIT;
                    end
                end
                WRITE_WAIT: begin
                    if (mem_rsp_valid_i && mem_rsp_ready_o) begin
                        if (write_second_q) begin
                            state_q <= RESULT;
                        end else begin
                            write_second_q <= 1'b1;
                            state_q <= WRITE_REQ;
                        end
                    end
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
