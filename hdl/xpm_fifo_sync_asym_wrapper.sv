/* Patrick Chu (p96chu)

XPM_FIFO_SYNC asymmetrical wrapper. NO simulation version (too complex to write, not really needed)
To be used for interpolator read and write FIFOs (since interpolator lives on mem_clk)
Always fwft, allows prog_full and prog_empty, allows asymmetrical WR-RD widths.

*/

`timescale 1ns / 1ps
`default_nettype none

module xpm_fifo_sync_asym_wrapper #(
    WR_DEPTH = 512,
    WR_WIDTH = 128,
    RD_WIDTH = 128,

    PROG_EMPTY_EN     = 0,
    PROG_EMPTY_THRESH = (WR_DEPTH * WR_WIDTH / RD_WIDTH / 2),
    PROG_FULL_EN      = 0,
    PROG_FULL_THRESH  = (WR_DEPTH / 2)
) (
    input   wire                clk_i,
    input   wire                rst_i,
    output logic                rst_busy_o,

    input   wire                wr_en_i,
    input   wire [WR_WIDTH-1:0] din_i,
    input   wire                rd_en_i,
    output logic [RD_WIDTH-1:0] dout_o,

    output logic                full_o,
    output logic                empty_o,

    output logic                prog_full_o,
    output logic                prog_empty_o,

    output logic                overflow_o,
    output logic                underflow_o
);

    localparam LOG_WR_DEPTH = $clog2(WR_DEPTH);
    localparam RD_DEPTH = WR_DEPTH * WR_WIDTH / RD_WIDTH;
    localparam LOG_RD_DEPTH = $clog2(RD_DEPTH);

    logic wr_rst_busy, rd_rst_busy;
    // xpm_fifo_sync: Synchronous FIFO
    // Xilinx Parameterized Macro, version 2026.2

    xpm_fifo_sync #(
        .CASCADE_HEIGHT(0),
        .DOUT_RESET_VALUE("0"),
        .ECC_MODE("no_ecc"),
        .EN_SIM_ASSERT_ERR("warning"),
        .FIFO_MEMORY_TYPE("block"),
        .FIFO_READ_LATENCY(0),
        .FIFO_WRITE_DEPTH(WR_DEPTH),
        .FULL_RESET_VALUE(0),
        .PROG_EMPTY_THRESH(PROG_EMPTY_THRESH),
        .PROG_FULL_THRESH(PROG_FULL_THRESH),
        .RD_DATA_COUNT_WIDTH(LOG_RD_DEPTH + 1),
        .READ_DATA_WIDTH(RD_WIDTH),
        .READ_MODE("fwft"),
        .SIM_ASSERT_CHK(1),
        .USE_ADV_FEATURES({"0", PROG_EMPTY_EN ? "3" : "1", "0", PROG_FULL_EN ? "3" : "1"}),
        .WAKEUP_TIME(0),
        .WRITE_DATA_WIDTH(WR_WIDTH),
        .WR_DATA_COUNT_WIDTH(LOG_WR_DEPTH + 1)
    ) xpm_fifo_sync_inst (
        .sleep('0),
        .wr_clk(clk_i),
        .rst(rst_i),
        .wr_rst_busy(wr_rst_busy),
        .wr_en(wr_en_i),
        .din(din_i),
        .wr_ack(),
        .full(full_o),
        .almost_full(),
        .prog_full(prog_full_o),
        .overflow(overflow_o),
        .wr_data_count(),
        .rd_rst_busy(rd_rst_busy),
        .rd_en(rd_en_i),
        .dout(dout_o),
        .data_valid(),
        .empty(empty_o),
        .almost_empty(),
        .prog_empty(prog_empty_o),
        .underflow(underflow_o),
        .rd_data_count(),
        .injectsbiterr('0),
        .injectdbiterr('0),
        .sbiterr(),
        .dbiterr()
    );
    // End of xpm_fifo_sync_inst instantiation

    assign rst_busy_o = wr_rst_busy || rd_rst_busy;
endmodule

`default_nettype wire

// instantiation template
/*
    xpm_fifo_sync_asym_wrapper #(
        .WR_DEPTH(),
        .WR_WIDTH(),
        .RD_WIDTH(),

        .PROG_EMPTY_EN    (),
        .PROG_EMPTY_THRESH(),
        .PROG_FULL_EN     (),
        .PROG_FULL_THRESH ()
    ) [NAME] (
        .clk_i       (),
        .rst_i       (),
        .rst_busy_o  (),

        .wr_en_i     (),
        .din_i       (),
        .rd_en_i     (),
        .dout_o      (),

        .full_o      (),
        .empty_o     (),

        .prog_full_o (),
        .prog_empty_o(),

        .overflow_o  (),
        .underflow_o ()
    );
*/
