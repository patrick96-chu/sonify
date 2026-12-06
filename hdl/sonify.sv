// Bing-Dong Liu (bingdong)

`timescale 1ns / 1ps
`default_nettype none

module sonify #(
    parameter bit USE_HUNGARIAN = 0
) (
    input  logic         clk_i,
    input  logic         rst_i,
    input  logic         valid_i,
    output logic         ready_o,
    input  logic [31:0]  iterations_i,
    input  logic [23:0]  target_addr_i,
    input  logic         ready_i,
    output logic         valid_o,
    output logic [31:0]  iterations_done_o,
    output logic [31:0]  swaps_o,
    output logic         memreq_en_o,
    output logic         memreq_we_o,
    output logic [23:0]  memreq_addr_o,
    output logic [127:0] memreq_din_o,
    output logic [15:0]  memreq_sel_o,
    input  logic         memreq_busy_i,
    input  logic         memreq_ack_i,
    input  logic [127:0] memreq_dout_i
);
    typedef enum logic [2:0] {IDLE, INIT_REQ, INIT_WAIT, RUN, RESULT} state_t;
    state_t        state_q;
    logic [15:0]   init_index_q;
    logic [31:0]   limit_q, iterations_q, swaps_q;
    logic [23:0]   target_addr_q;
    logic          run_active, worker_rst, worker_valid, worker_swapped;
    logic          worker_mem_valid, worker_mem_ready, worker_mem_write;
    logic [1:0]    worker_mem_kind;
    logic [15:0]   worker_mem_index;
    logic [23:0]   worker_mem_wdata;
    logic          worker_rsp_valid, worker_rsp_ready;
    logic          mem_valid, mem_ready, mem_write, rsp_valid, rsp_ready;
    logic [1:0]    mem_kind;
    logic [15:0]   mem_index;
    logic [23:0]   mem_wdata, mem_rdata;
    assign ready_o = !rst_i && (state_q == IDLE);
    assign valid_o = !rst_i && (state_q == RESULT);
    assign iterations_done_o = iterations_q;
    assign swaps_o = swaps_q;
    assign run_active = !rst_i && (state_q == RUN);
    // reset between jobs and preserve the sampler sequence between iterations
    assign worker_rst = rst_i || (state_q != RUN);
    assign worker_mem_ready = run_active && mem_ready;
    assign worker_rsp_valid = run_active && rsp_valid;
    if (USE_HUNGARIAN) begin : gen_hungarian
        assign worker_swapped = 0;

        sonify_hungarian_controller worker (
            .clk_i           (clk_i),
            .rst_i           (worker_rst),
            .valid_i         (run_active),
            .ready_o         (),
            .ready_i         (run_active),
            .valid_o         (worker_valid),
            .mem_req_valid_o (worker_mem_valid),
            .mem_req_ready_i (worker_mem_ready),
            .mem_write_o     (worker_mem_write),
            .mem_kind_o      (worker_mem_kind),
            .mem_index_o     (worker_mem_index),
            .mem_wdata_o     (worker_mem_wdata),
            .mem_rsp_valid_i (worker_rsp_valid),
            .mem_rsp_ready_o (worker_rsp_ready),
            .mem_rdata_i     (mem_rdata)
        );
    end else begin : gen_swap

        sonify_swap_controller worker (
            .clk_i           (clk_i),
            .rst_i           (worker_rst),
            .valid_i         (run_active),
            .ready_o         (),
            .ready_i         (run_active),
            .valid_o         (worker_valid),
            .swapped_o       (worker_swapped),
            .mem_req_valid_o (worker_mem_valid),
            .mem_req_ready_i (worker_mem_ready),
            .mem_write_o     (worker_mem_write),
            .mem_kind_o      (worker_mem_kind),
            .mem_index_o     (worker_mem_index),
            .mem_wdata_o     (worker_mem_wdata),
            .mem_rsp_valid_i (worker_rsp_valid),
            .mem_rsp_ready_o (worker_rsp_ready),
            .mem_rdata_i     (mem_rdata)
        );
    end

    sonify_mem_adapter memory_inst (
        .clk_i         (clk_i),
        .rst_i         (rst_i),
        .target_addr_i (target_addr_q),
        .req_valid_i   (mem_valid),
        .req_ready_o   (mem_ready),
        .write_i       (mem_write),
        .kind_i        (mem_kind),
        .index_i       (mem_index),
        .wdata_i       (mem_wdata),
        .rsp_valid_o   (rsp_valid),
        .rsp_ready_i   (rsp_ready),
        .rdata_o       (mem_rdata),
        .memreq_en_o   (memreq_en_o),
        .memreq_we_o   (memreq_we_o),
        .memreq_addr_o (memreq_addr_o),
        .memreq_din_o  (memreq_din_o),
        .memreq_sel_o  (memreq_sel_o),
        .memreq_busy_i (memreq_busy_i),
        .memreq_ack_i  (memreq_ack_i),
        .memreq_dout_i (memreq_dout_i)
    );

    always_comb begin
        mem_valid = 0;
        mem_write = 1;
        mem_kind = 0;
        mem_index = init_index_q;
        mem_wdata = {8'd0, init_index_q};
        rsp_ready = 0;
        case (state_q)
            INIT_REQ: mem_valid = !rst_i;
            INIT_WAIT: rsp_ready = !rst_i;
            RUN: begin
                mem_valid = worker_mem_valid;
                mem_write = worker_mem_write;
                mem_kind = worker_mem_kind;
                mem_index = worker_mem_index;
                mem_wdata = worker_mem_wdata;
                rsp_ready = worker_rsp_ready;
            end
            default: begin end
        endcase
    end

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            state_q <= IDLE;
            init_index_q <= 0;
            limit_q <= 0;
            iterations_q <= 0;
            swaps_q <= 0;
            target_addr_q <= 0;
        end else begin
            case (state_q)
                IDLE: begin
                    if (valid_i && ready_o) begin
                        limit_q <= iterations_i;
                        target_addr_q <= target_addr_i;
                        init_index_q <= 0;
                        iterations_q <= 0;
                        swaps_q <= 0;
                        state_q <= INIT_REQ;
                    end
                end
                INIT_REQ: begin
                    if (mem_valid && mem_ready) state_q <= INIT_WAIT;
                end
                INIT_WAIT: begin
                    if (rsp_valid && rsp_ready) begin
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
                    if (worker_valid && run_active) begin
                        iterations_q <= iterations_q + 1;
                        if (worker_swapped) swaps_q <= swaps_q + 1;
                        if (iterations_q + 1 == limit_q) state_q <= RESULT;
                    end
                end
                RESULT: begin
                    if (valid_o && ready_i) state_q <= IDLE;
                end
                default: state_q <= IDLE;
            endcase
        end
    end
endmodule

`default_nettype wire
