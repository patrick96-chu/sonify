// Bing-Dong Liu (bingdong)

`include "definitions.sv"
`timescale 1ns / 1ps
`default_nettype none

module sonify_mem_adapter
    import definitions::*;
(
    input  wire          clk_i,
    input  wire          rst_i,
    input  wire  [23:0]  target_addr_i,
    input  wire          req_valid_i,
    output logic         req_ready_o,
    input  wire          write_i,
    input  wire  [1:0]   kind_i,
    input  wire  [15:0]  index_i,
    input  wire  [23:0]  wdata_i,
    output logic         rsp_valid_o,
    input  wire          rsp_ready_i,
    output logic [23:0]  rdata_o,
    output logic         memreq_en_o,
    output logic         memreq_we_o,
    output logic [23:0]  memreq_addr_o,
    output logic [127:0] memreq_din_o,
    output logic [15:0]  memreq_sel_o,
    input  wire          memreq_busy_i,
    input  wire          memreq_ack_i,
    input  wire  [127:0] memreq_dout_i
);
    localparam logic [1:0] MEM_PERM   = 0;
    localparam logic [1:0] MEM_SOURCE = 1;
    localparam logic [1:0] MEM_TARGET = 2;
    logic        pending_q, valid_q;
    logic        write_q;
    logic [1:0]  kind_q;
    logic [6:0]  bit_offset, offset_q, response_offset;
    logic [23:0] data_q;
    logic        available, accepted, response_write;
    logic [1:0]  response_kind;
    assign available = !rst_i && !pending_q && !valid_q;
    assign memreq_en_o = available && req_valid_i;
    assign memreq_we_o = write_i;
    assign req_ready_o = available && !memreq_busy_i;
    assign accepted = memreq_en_o && !memreq_busy_i;
    assign rsp_valid_o = !rst_i && valid_q;
    assign rdata_o = data_q;
    assign response_offset = pending_q ? offset_q : bit_offset;
    assign response_kind = pending_q ? kind_q : kind_i;
    assign response_write = pending_q ? write_q : write_i;

    logic [32:0] q5_prod;
    logic [15:0] q5;
    logic [2:0]  r5;
    logic [4:0]  dig_sum_lo, dig_sum_hi;
    logic [5:0]  dig_sum;
    assign q5_prod = index_i * 17'd104858;
    assign q5 = q5_prod >> 19;
    assign dig_sum_lo = {1'b0, index_i[3:0]} + {1'b0, index_i[7:4]};
    assign dig_sum_hi = {1'b0, index_i[11:8]} + {1'b0, index_i[15:12]};
    assign dig_sum = {1'b0, dig_sum_lo} + {1'b0, dig_sum_hi};

    // %5
    always_comb begin
        case (dig_sum)
            0, 5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 55, 60: r5 = 0;
            1, 6, 11, 16, 21, 26, 31, 36, 41, 46, 51, 56: r5 = 1;
            2, 7, 12, 17, 22, 27, 32, 37, 42, 47, 52, 57: r5 = 2;
            3, 8, 13, 18, 23, 28, 33, 38, 43, 48, 53, 58: r5 = 3;
            4, 9, 14, 19, 24, 29, 34, 39, 44, 49, 54, 59: r5 = 4;
            default: r5 = 0;
        endcase
    end

    always_comb begin
        memreq_addr_o = 0;
        bit_offset = 0;
        case (kind_i)
            MEM_PERM: begin
                memreq_addr_o = DESTID_ADDR_OFFSET + 24'(index_i >> 3);
                bit_offset = {index_i[2:0], 4'b0};
            end
            MEM_SOURCE: begin
                memreq_addr_o = SDDATA_ADDR_OFFSET + 24'(index_i >> 1);
                bit_offset = index_i[0] ? 96 : 32;
            end
            MEM_TARGET: begin
                memreq_addr_o = target_addr_i + 24'(q5);
                bit_offset = 7'(r5 * 24);
            end
            default: begin end
        endcase
        memreq_din_o = 0;
        memreq_din_o[{index_i[2:0], 4'b0} +: 16] = wdata_i[15:0];
        memreq_sel_o = write_i ? (16'h0003 << {index_i[2:0], 1'b0}) : 16'hffff;
    end

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            pending_q <= 0;
            valid_q <= 0;
            data_q <= 0;
            write_q <= 0;
            kind_q <= 0;
            offset_q <= 0;
        end else begin
            if (valid_q && rsp_ready_i) begin
                valid_q <= 0;
            end
            if (accepted) begin
                pending_q <= 1;
                write_q <= write_i;
                kind_q <= kind_i;
                offset_q <= bit_offset;
            end
            // capture the ack even when it arrives with request acceptance
            if (memreq_ack_i && (pending_q || accepted)) begin
                pending_q <= 0;
                valid_q <= 1;
                if (response_write) begin
                    data_q <= 0;
                end else if (response_kind == MEM_PERM) begin
                    data_q <= {8'd0, memreq_dout_i[response_offset +: 16]};
                end else begin
                    data_q <= memreq_dout_i[response_offset +: 24];
                end
            end
        end
    end
endmodule

`default_nettype wire
