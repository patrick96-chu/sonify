// Bing-Dong Liu (bingdong)

`timescale 1ns / 1ps
`default_nettype none

module sonify_hungarian_controller (
    input  wire         clk_i,
    input  wire         rst_i,
    input  wire         valid_i,
    output logic        ready_o,
    input  wire         ready_i,
    output logic        valid_o,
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
        GET_ID,
        READ_REQ,
        READ_WAIT,
        FEED_BATCH,
        GET_ASSIGNMENT,
        WRITE_REQ,
        WRITE_WAIT,
        RESULT
    } state_t;
    state_t        state_q;
    logic   [15:0] src_id_q, dst_id_q;
    logic   [23:0] src_rgb_q, dst_rgb_q;
    logic   [1:0]  read_step_q;
    logic          input_last_q;
    logic   [15:0] write_src_q, write_dst_q;
    logic          write_last_q;
    logic          sample_valid, sample_ready;
    logic   [15:0] sample_id;
    logic          sample_last;
    logic          batch_in_valid, batch_in_ready;
    logic          batch_out_valid, batch_out_ready;
    logic   [15:0] batch_src_id, batch_dst_id;
    logic          batch_last;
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
        .clk_i      (clk_i),
        .rst_i      (rst_i),
        .ready_i    (sample_ready),
        .valid_o    (sample_valid),
        .pixel_id_o (sample_id),
        .last_o     (sample_last)
    );

    sonify_hungarian_batch batch_engine (
        .clk_i     (clk_i),
        .rst_i     (rst_i),
        .valid_i   (batch_in_valid),
        .ready_o   (batch_in_ready),
        .src_id_i  (src_id_q),
        .src_rgb_i (src_rgb_q),
        .dst_id_i  (dst_id_q),
        .dst_rgb_i (dst_rgb_q),
        .ready_i   (batch_out_ready),
        .valid_o   (batch_out_valid),
        .src_id_o  (batch_src_id),
        .dst_id_o  (batch_dst_id),
        .last_o    (batch_last)
    );

    always_comb begin
        mem_write_o = 1'b0;
        mem_kind_o = MEM_PERM;
        mem_index_o = src_id_q;
        mem_wdata_o = 0;
        if (state_q == WRITE_REQ) begin
            mem_write_o = 1'b1;
            mem_index_o = write_src_q;
            mem_wdata_o = {8'd0, write_dst_q};
        end else begin
            case (read_step_q)
                1: begin
                    mem_kind_o = MEM_SOURCE;
                end
                2: begin
                    mem_kind_o = MEM_TARGET;
                    mem_index_o = dst_id_q;
                end
                default: begin end
            endcase
        end
    end

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            state_q <= IDLE;
            read_step_q <= 0;
        end else begin
            case (state_q)
                IDLE: begin
                    if (valid_i && ready_o) begin
                        state_q <= GET_ID;
                    end
                end
                GET_ID: begin
                    if (sample_valid && sample_ready) begin
                        src_id_q <= sample_id;
                        input_last_q <= sample_last;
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
                            0: dst_id_q <= mem_rdata_i[15:0];
                            1: src_rgb_q <= mem_rdata_i;
                            2: dst_rgb_q <= mem_rdata_i;
                            default: begin end
                        endcase
                        if (read_step_q == 2) begin
                            state_q <= FEED_BATCH;
                        end else begin
                            read_step_q <= read_step_q + 1;
                            state_q <= READ_REQ;
                        end
                    end
                end
                FEED_BATCH: begin
                    if (batch_in_valid && batch_in_ready) begin
                        if (input_last_q) begin
                            state_q <= GET_ASSIGNMENT;
                        end else begin
                            state_q <= GET_ID;
                        end
                    end
                end
                GET_ASSIGNMENT: begin
                    if (batch_out_valid && batch_out_ready) begin
                        write_src_q <= batch_src_id;
                        write_dst_q <= batch_dst_id;
                        write_last_q <= batch_last;
                        state_q <= WRITE_REQ;
                    end
                end
                WRITE_REQ: begin
                    if (mem_req_valid_o && mem_req_ready_i) begin
                        state_q <= WRITE_WAIT;
                    end
                end
                WRITE_WAIT: begin
                    if (mem_rsp_valid_i && mem_rsp_ready_o) begin
                        if (write_last_q) begin
                            state_q <= RESULT;
                        end else begin
                            state_q <= GET_ASSIGNMENT;
                        end
                    end
                end
                RESULT: begin
                    if (valid_o && ready_i) begin
                        state_q <= IDLE;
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