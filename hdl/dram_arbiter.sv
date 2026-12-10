`timescale 1ns / 1ps
`default_nettype none

module dram_arbiter #(
    parameter int N = 4,
    parameter int ADDR_W = 24,
    parameter int DEPTH = 16
)(
    input  wire                 clk,
    input  wire                 rst,

    input  wire  [N - 1:0]      memreq_en_i,
    input  wire  [N - 1:0]      memreq_we_i,
    input  wire  [ADDR_W - 1:0] memreq_addr_i [N - 1:0],
    input  wire  [15:0]         memreq_aux_i  [N - 1:0],
    input  wire  [127:0]        memreq_din_i  [N - 1:0],
    input  wire  [15:0]         memreq_sel_i  [N - 1:0],
    output logic [N - 1:0]      memreq_busy_o,
    output logic [N - 1:0]      memreq_ack_o,
    output logic [15:0]         memreq_aux_o,
    output logic [127:0]        memreq_dout_o,

    output logic                wb_cyc,
    output logic                wb_stb,
    output logic                wb_we,
    output logic [ADDR_W - 1:0] wb_addr,
    output logic [15:0]         wb_aux_o,
    output logic [127:0]        wb_wdata,
    output logic [15:0]         wb_sel,
    input  wire                 wb_stall,
    input  wire                 wb_ack,
    input  wire  [15:0]         wb_aux_i,
    input  wire  [127:0]        wb_rdata
);
    localparam int ID_W = (N > 1) ? $clog2(N) : 1;
    // lowest idx w/ req is chosen:
    logic [ID_W - 1:0] give;
    logic exists;
    always_comb begin
        give = 0;
        exists = 0;
        for (int i = N - 1; i >= 0; i--)
            if (memreq_en_i[i]) begin
                give = ID_W'(i);
                exists = 1;
            end
    end
    // command fifo:
    logic full;
    logic empty;
    logic [ID_W - 1:0] queued_id;
    logic accept;
    assign accept = wb_stb && !wb_stall;
    command_fifo #(.DEPTH(DEPTH), .WIDTH(ID_W)) mcf(
        .clk(clk),
        .rst(rst),
        .write(accept),
        .command_in(give),
        .full(full),
        .command_out(queued_id),
        .read(wb_ack),
        .empty(empty)
    );
    // satisfy queued req
    assign wb_stb = exists && !full;
    assign wb_cyc = wb_stb || !empty;
    assign wb_we = memreq_we_i[give];
    assign wb_addr = memreq_addr_i[give];
    assign wb_aux_o = memreq_aux_i[give];
    assign wb_wdata = memreq_din_i[give];
    assign wb_sel = memreq_we_i[give] ? memreq_sel_i[give] : 16'hFFFF;
    // wait if stall, full fifo, or higher priority
    logic higher;
    always_comb begin
        higher = 0;
        for (int i = 0; i < N; i++) begin
            memreq_busy_o[i] = wb_stall || full || higher;
            higher = higher || memreq_en_i[i];
        end
    end
    // ack:
    assign memreq_aux_o = wb_aux_i;
    assign memreq_dout_o = wb_rdata;
    always_comb begin
        for (int i = 0; i < N; i++)
            memreq_ack_o[i] = wb_ack && (queued_id == ID_W'(i));
    end
endmodule

`default_nettype wire
