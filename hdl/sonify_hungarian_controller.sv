// Bing-Dong Liu (bingdong)

`timescale 1ns / 1ps
`default_nettype none

module sonify_hungarian_controller (
    input  logic clk_i,
    input  logic rst_i,
    input  logic valid_i,
    output logic ready_o,
    input  logic ready_i,
    output logic valid_o,
    // each read or write gets one response and only one request is outstanding
    output logic mem_req_valid_o,
    input  logic mem_req_ready_i,
    output logic mem_write_o,
    output logic [1:0] mem_kind_o,
    output logic [15:0] mem_index_o,
    output logic [23:0] mem_wdata_o,
    input  logic mem_rsp_valid_i,
    output logic mem_rsp_ready_o,
    input  logic [23:0] mem_rdata_i
);
    localparam logic [1:0] MEM_PERM   = 0;
    localparam logic [1:0] MEM_SOURCE = 1;
    localparam logic [1:0] MEM_TARGET = 2;
    typedef enum logic [3:0] {
        IDLE,
        GET_ID,
        READ_REQ,
        READ_WAIT,
        FEED_BATCH,
        GET_ASSIGNMENT,
        WRITE_REQ,
        WRITE_WAIT,
        RESULT
    } state_t;
    state_t state_q;
    logic [15:0] src_id_q, dst_id_q;
    logic [23:0] src_rgb_q, dst_rgb_q;
    logic [1:0] read_step_q;
    logic input_last_q;
    logic [15:0] write_src_q, write_dst_q;
    logic write_last_q;
    logic sample_valid, sample_ready;
    logic [15:0] sample_id;
    logic sample_last;
    logic batch_in_valid, batch_in_ready;
    logic batch_out_valid, batch_out_ready;
    logic [15:0] batch_src_id, batch_dst_id;
    logic batch_last;
    assign ready_o = !rst_i && (state_q == IDLE);
    assign valid_o = !rst_i && (state_q == RESULT);
    assign sample_ready = !rst_i && (state_q == GET_ID);
    assign batch_in_valid = !rst_i && (state_q == FEED_BATCH);
    assign batch_out_ready = !rst_i &&
                             (state_q == GET_ASSIGNMENT);
    assign mem_req_valid_o = !rst_i &&
                            ((state_q == READ_REQ) ||
                             (state_q == WRITE_REQ));
    assign mem_rsp_ready_o = !rst_i &&
                            ((state_q == READ_WAIT) ||
                             (state_q == WRITE_WAIT));

    sonify_batch_sampler source_sampler (
        .clk_i(clk_i),
        .rst_i(rst_i),
        .ready_i(sample_ready),
        .valid_o(sample_valid),
        .pixel_id_o(sample_id),
        .last_o(sample_last)
    );

    sonify_hungarian_batch batch_engine (
        .clk_i(clk_i),
        .rst_i(rst_i),
        .valid_i(batch_in_valid),
        .ready_o(batch_in_ready),
        .src_id_i(src_id_q),
        .src_rgb_i(src_rgb_q),
        .dst_id_i(dst_id_q),
        .dst_rgb_i(dst_rgb_q),
        .ready_i(batch_out_ready),
        .valid_o(batch_out_valid),
        .src_id_o(batch_src_id),
        .dst_id_o(batch_dst_id),
        .last_o(batch_last)
    );
    // todo: memory request routing, state machine
endmodule

`default_nettype wire
