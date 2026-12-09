// Bing-Dong Liu (bingdong)

`timescale 1ns / 1ps
`default_nettype none

module sonify_search (
    input  logic        clk_i,
    input  logic        rst_i,
    input  logic        valid_i,
    output logic        ready_o,
    input  logic [31:0] iterations_i,
    input  logic        ready_i,
    output logic        valid_o,
    output logic [31:0] attempts_o,
    output logic [31:0] swaps_o,
    output logic        mem_req_valid_o,
    input  logic        mem_req_ready_i,
    output logic        mem_write_o,
    output logic [1:0]  mem_kind_o,
    output logic [15:0] mem_index_o,
    output logic [23:0] mem_wdata_o,
    input  logic        mem_rsp_valid_i,
    output logic        mem_rsp_ready_o,
    input  logic [23:0] mem_rdata_i
);
    typedef enum logic [2:0] {
        IDLE,
        INIT_REQ,
        INIT_WAIT,
        RUN,
        RESULT
    } state_t;
    state_t        state_q;
    logic   [15:0] init_index_q;
    logic   [31:0] limit_q;
    logic   [31:0] attempts_q, swaps_q;
    logic          run_active, worker_rst;
    logic          pair_valid, ctrl_ready;
    logic   [15:0] pair_a, pair_b;
    logic          ctrl_result_valid, ctrl_swapped;
    logic          ctrl_mem_valid, ctrl_mem_ready, ctrl_mem_write;
    logic   [1:0]  ctrl_mem_kind;
    logic   [15:0] ctrl_mem_index;
    logic   [23:0] ctrl_mem_wdata;
    logic          ctrl_mem_rsp_valid, ctrl_mem_rsp_ready;
    assign ready_o = !rst_i && (state_q == IDLE);
    assign valid_o = !rst_i && (state_q == RESULT);
    assign attempts_o = attempts_q;
    assign swaps_o = swaps_q;
    assign run_active = !rst_i && (state_q == RUN);
    // reset between jobs and preserve the sampler sequence between attempts
    assign worker_rst = rst_i || (state_q != RUN);
    assign ctrl_mem_ready = run_active && mem_req_ready_i;
    assign ctrl_mem_rsp_valid = run_active && mem_rsp_valid_i;

    sonify_pair_sampler pair_sampler_inst (
        .clk_i   (clk_i),
        .rst_i   (worker_rst),
        .ready_i (ctrl_ready),
        .valid_o (pair_valid),
        .id_a_o  (pair_a),
        .id_b_o  (pair_b)
    );

    sonify_swap_controller controller_inst (
        .clk_i           (clk_i),
        .rst_i           (worker_rst),
        .valid_i         (pair_valid),
        .ready_o         (ctrl_ready),
        .id_a_i          (pair_a),
        .id_b_i          (pair_b),
        .ready_i         (run_active),
        .valid_o         (ctrl_result_valid),
        .swapped_o       (ctrl_swapped),
        .mem_req_valid_o (ctrl_mem_valid),
        .mem_req_ready_i (ctrl_mem_ready),
        .mem_write_o     (ctrl_mem_write),
        .mem_kind_o      (ctrl_mem_kind),
        .mem_index_o     (ctrl_mem_index),
        .mem_wdata_o     (ctrl_mem_wdata),
        .mem_rsp_valid_i (ctrl_mem_rsp_valid),
        .mem_rsp_ready_o (ctrl_mem_rsp_ready),
        .mem_rdata_i     (mem_rdata_i)
    );

    always_comb begin
        mem_req_valid_o = 1'b0;
        mem_write_o = 1'b0;
        mem_kind_o = 0;
        mem_index_o = init_index_q;
        mem_wdata_o = {8'd0, init_index_q};
        mem_rsp_ready_o = 1'b0;
        case (state_q)
            INIT_REQ: begin
                mem_req_valid_o = !rst_i;
                mem_write_o = 1'b1;
            end
            INIT_WAIT: begin
                mem_rsp_ready_o = !rst_i;
            end
            RUN: begin
                mem_req_valid_o = ctrl_mem_valid;
                mem_write_o = ctrl_mem_write;
                mem_kind_o = ctrl_mem_kind;
                mem_index_o = ctrl_mem_index;
                mem_wdata_o = ctrl_mem_wdata;
                mem_rsp_ready_o = ctrl_mem_rsp_ready;
            end
            default: begin end
        endcase
    end

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            state_q <= IDLE;
            init_index_q <= 0;
            limit_q <= 0;
            attempts_q <= 0;
            swaps_q <= 0;
        end else begin
            case (state_q)
                IDLE: begin
                    if (valid_i && ready_o) begin
                        limit_q <= iterations_i;
                        init_index_q <= 0;
                        attempts_q <= 0;
                        swaps_q <= 0;
                        state_q <= INIT_REQ;
                    end
                end
                INIT_REQ: begin
                    if (mem_req_valid_o && mem_req_ready_i) begin
                        state_q <= INIT_WAIT;
                    end
                end
                INIT_WAIT: begin
                    if (mem_rsp_valid_i && mem_rsp_ready_o) begin
                        if (init_index_q == 57599) begin
                            if (limit_q == 0) begin
                                state_q <= RESULT;
                            end else begin
                                state_q <= RUN;
                            end
                        end else begin
                            init_index_q <= init_index_q + 1;
                            state_q <= INIT_REQ;
                        end
                    end
                end
                RUN: begin
                    if (ctrl_result_valid && run_active) begin
                        attempts_q <= attempts_q + 1;
                        if (ctrl_swapped) begin
                            swaps_q <= swaps_q + 1;
                        end
                        if ((attempts_q + 1) == limit_q) begin
                            state_q <= RESULT;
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