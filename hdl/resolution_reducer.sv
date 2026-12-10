`default_nettype none
`timescale 1ns / 1ps

module resolution_reducer #(parameter HRES=1280, parameter VRES=720, parameter SCALE=4) (
    input   wire        clk,
    input   wire        rst,
    input   wire [10:0] h_count_i,
    input   wire  [9:0] v_count_i,
    input   wire  [7:0] data_i [3],
    input   wire        data_v_i,

    output logic [10:0] h_count_o,
    output logic  [9:0] v_count_o,
    output logic  [7:0] data_o [3],
    output logic        data_v_o
);
    localparam int S_W = $clog2(SCALE);
    localparam int SUM_W = 8 + 2 * S_W;
    localparam int DEPTH = 1 << $clog2(HRES / SCALE);
    // fifo:
    logic fifo_busy, fifo_rd_en, fifo_wr_en, frame_start;
    assign frame_start = data_v_i && h_count_i == 0 && v_count_i == 0;
    logic [3 * SUM_W - 1:0] fifo_din, fifo_dout;
    xpm_fifo_sync_wrapper #(.FIFO_MEMORY_TYPE("distributed"), .DEPTH(DEPTH), .WIDTH(3 * SUM_W)) sums (
        .clk_i(clk),
        .rst_i(rst || frame_start),
        .rst_busy_o(fifo_busy),
        .wr_en_i(fifo_wr_en),
        .din_i(fifo_din),
        .rd_en_i(fifo_rd_en),
        .dout_o(fifo_dout),
        .full_o(),
        .empty_o());
    logic [SUM_W - 1:0] above [3];
    assign {above[2], above[1], above[0]} = fifo_dout;
    // wait for first pixel:
    logic active, valid, valid_1;
    assign valid = data_v_i && (active || (frame_start && !fifo_busy));
    // sum SCALE pixels along the row:
    logic fc, lc, fr, lr;
    assign fc = (h_count_i[S_W - 1:0] == 0);
    assign lc = (h_count_i[S_W - 1:0] == SCALE - 1);
    assign fr = (v_count_i[S_W - 1:0] == 0);
    assign lr = (v_count_i[S_W - 1:0] == SCALE - 1);
    assign fifo_rd_en = valid && lc && !fr;
    logic [SUM_W - 1:0] row_sum [3];
    logic fr_1, lr_1;
    logic [10:0] h_count_1;
    logic [9:0] v_count_1;
    always_ff @(posedge clk) begin
        active <= rst ? 0 : (active || valid);
        valid_1 <= rst ? 0 : (valid && lc);
        if (valid) begin
            for (int c = 0; c < 3; c++) row_sum[c] <= (fc ? 0 : row_sum[c]) + data_i[c];
        end
        if (valid && lc) begin
            fr_1 <= fr;
            lr_1 <= lr;
            h_count_1 <= h_count_i >> S_W;
            v_count_1 <= v_count_i >> S_W;
        end
    end
    // add to rows above, then save or average depending on row:
    logic [SUM_W - 1:0] block [3];
    always_comb begin
        for (int c = 0; c < 3; c++) block[c] = row_sum[c] + (fr_1 ? 0 : above[c]);
    end
    assign fifo_din = {block[2], block[1], block[0]};
    assign fifo_wr_en = valid_1 && !lr_1;
    always_ff @(posedge clk) begin
        data_v_o <= rst ? 0 : (valid_1 && lr_1);
        if (valid_1 && lr_1) begin
            h_count_o <= h_count_1;
            v_count_o <= v_count_1;
            for (int c = 0; c < 3; c++)
                data_o[c] <= block[c] >> (2 * S_W);
        end
    end
endmodule

`default_nettype wire
