`timescale 1ns / 1ps
`default_nettype none

module image_writer #(
    parameter int WIDTH = 320,
    parameter int HEIGHT = 180,
    parameter logic [23:0] SOURCE_ADDR = 24'h000000,
    parameter logic [23:0] TARGET_ADDR = 24'h180000
)(
    input  wire          clk,

    input  wire          target,
    input  wire  [39:0]  d_out,
    input  wire          empty,
    output logic         rd_en,

    output logic         memreq_en_o,
    output logic         memreq_we_o,
    output logic [23:0]  memreq_addr_o,
    output logic [127:0] memreq_din_o,
    output logic [15:0]  memreq_sel_o,
    input  wire          memreq_busy_i
);
    localparam int X_W = $clog2(WIDTH);
    localparam int Y_W = $clog2(HEIGHT);
    logic [15:0] idx;
    logic [23:0] rgb;
    assign {idx, rgb} = d_out;
    // wait for both pixels
    logic [23:0] even_rgb;
    assign memreq_en_o = !empty && (target || idx[0]);
    assign rd_en = !empty && ((!target && !idx[0]) || !memreq_busy_i);
    always_ff @(posedge clk) begin
        if (rd_en && !target && !idx[0]) even_rgb <= rgb;
    end
    // starting position = pixel * 128
    // n / d = (n * ceil(2^s / d)) >> s [s = 16 + clog2(d)]
    localparam int S_W = 16 + $clog2(WIDTH);
    localparam int S_5 = 16 + $clog2(5);
    localparam logic [16:0] M_W = ((1 << S_W) + WIDTH - 1) / WIDTH;
    localparam logic [16:0] M_5 = ((1 << S_5) + 5 - 1) / 5;
    logic [32:0] y_prod, q5_prod;
    logic [15:0] q5;
    logic [2:0] r5;
    assign y_prod = idx * M_W;
    assign q5_prod = idx * M_5;
    assign q5 = q5_prod >> S_5;
    assign r5 = idx - q5 * 5;
    logic [Y_W - 1:0] y;
    logic [X_W - 1:0] x;
    logic [14:0] y_pos;
    logic [15:0] x_pos, x_pos_even;
    assign y = y_prod >> S_W;
    assign x = idx - y * WIDTH;
    assign y_pos = y << 7;
    assign x_pos = x << 7;
    assign x_pos_even = (x - 1) << 7;
    // src {RGB[55:32], 0, Y[30:16], X[15:0]} per seed, even seed <> low half
    // tgt 5 pixels per word (sonify_mem_adapter MEM_TARGET)
    assign memreq_we_o = 1;
    always_comb begin
        if (target) begin
            memreq_addr_o = TARGET_ADDR + q5;
            memreq_din_o = {8'b0, {5{rgb}}};
            memreq_sel_o = 16'h0007 << (3 * r5);
        end else begin
            memreq_addr_o = SOURCE_ADDR + idx[15:1];
            memreq_din_o = {8'b0, rgb, 1'b0, y_pos, x_pos, 8'b0, even_rgb, 1'b0, y_pos, x_pos_even};
            memreq_sel_o = 16'hFFFF;
        end
    end
endmodule

`default_nettype wire
