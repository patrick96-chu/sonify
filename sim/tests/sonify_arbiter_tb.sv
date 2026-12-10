`timescale 1ns / 1ps
`default_nettype none

module sonify_arbiter_tb #(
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
    input  logic         competitor_en_i,
    output logic         competitor_busy_o,
    output logic         competitor_ack_o,
    output logic         memreq_en_o,
    output logic         memreq_we_o,
    output logic [23:0]  memreq_addr_o,
    output logic [127:0] memreq_din_o,
    output logic [15:0]  memreq_sel_o,
    input  logic         memreq_busy_i,
    input  logic         memreq_ack_i,
    input  logic [127:0] memreq_dout_i
);
    logic [1:0]   en, we, busy, ack;
    logic [23:0]  addr [1:0];
    logic [127:0] din [1:0];
    logic [15:0]  sel [1:0];
    logic [127:0] dout;
    assign en[0] = competitor_en_i;
    assign we[0] = 0;
    assign addr[0] = 0;
    assign din[0] = 0;
    assign sel[0] = 16'hffff;
    assign competitor_busy_o = busy[0];
    assign competitor_ack_o = ack[0];

    sonify #(.USE_HUNGARIAN(USE_HUNGARIAN)) sonify_inst (
        .clk_i, .rst_i, .valid_i, .ready_o, .iterations_i, .target_addr_i,
        .ready_i, .valid_o, .iterations_done_o, .swaps_o,
        .memreq_en_o(en[1]), .memreq_we_o(we[1]), .memreq_addr_o(addr[1]),
        .memreq_din_o(din[1]), .memreq_sel_o(sel[1]), .memreq_busy_i(busy[1]),
        .memreq_ack_i(ack[1]), .memreq_dout_i(dout)
    );

    dram_arbiter #(.N(2)) arbiter_inst (
        .clk(clk_i), .rst(rst_i), .memreq_en_i(en), .memreq_we_i(we),
        .memreq_addr_i(addr), .memreq_din_i(din), .memreq_sel_i(sel),
        .memreq_busy_o(busy), .memreq_ack_o(ack), .memreq_dout_o(dout),
        .wb_cyc(), .wb_stb(memreq_en_o), .wb_we(memreq_we_o),
        .wb_addr(memreq_addr_o), .wb_wdata(memreq_din_o), .wb_sel(memreq_sel_o),
        .wb_stall(memreq_busy_i), .wb_ack(memreq_ack_i), .wb_rdata(memreq_dout_i)
    );
endmodule

`default_nettype wire
