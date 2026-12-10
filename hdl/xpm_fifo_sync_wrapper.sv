/* Patrick Chu (p96chu)

XPM_FIFO_SYNC wrapper, including simulation version.
To be used for JFA post-prefetch FIFO and inter-pass FIFO
Always read latency 1, equal WR-RD widths.

*/

`include "definitions.sv"

`timescale 1ns / 1ps
`default_nettype none

module xpm_fifo_sync_wrapper #(
    /* verilator lint_off UNUSEDPARAM */
    FIFO_MEMORY_TYPE = "block",
    /* verilator lint_on UNUSEDPARAM */

    DEPTH   = 4096,
    WIDTH   = 16
) (
    input   wire             clk_i,
    input   wire             rst_i,
    output logic             rst_busy_o,

    input   wire             wr_en_i,
    input   wire [WIDTH-1:0] din_i,
    input   wire             rd_en_i,
    output logic [WIDTH-1:0] dout_o,

    output logic             full_o,
    output logic             empty_o,

    output logic             overflow_o,
    output logic             underflow_o
);

    localparam LOG_DEPTH = $clog2(DEPTH);

    `ifdef SYNTH
    logic wr_rst_busy, rd_rst_busy;
    // xpm_fifo_sync: Synchronous FIFO
    // Xilinx Parameterized Macro, version 2026.2
    xpm_fifo_sync #(
        .CASCADE_HEIGHT(0),
        .DOUT_RESET_VALUE("0"),
        .ECC_MODE("no_ecc"),
        .EN_SIM_ASSERT_ERR("warning"),
        .FIFO_MEMORY_TYPE(FIFO_MEMORY_TYPE),
        .FIFO_READ_LATENCY(1),
        .FIFO_WRITE_DEPTH(DEPTH),
        .FULL_RESET_VALUE(0),
        .PROG_EMPTY_THRESH(10),
        .PROG_FULL_THRESH(10),
        .RD_DATA_COUNT_WIDTH(LOG_DEPTH + 1),
        .READ_DATA_WIDTH(WIDTH),
        .READ_MODE("std"),
        .SIM_ASSERT_CHK(1),
        .USE_ADV_FEATURES("0101"),
        .WAKEUP_TIME(0),
        .WRITE_DATA_WIDTH(WIDTH),
        .WR_DATA_COUNT_WIDTH(LOG_DEPTH + 1)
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
        .prog_full(),
        .overflow(overflow_o),
        .wr_data_count(),
        .rd_rst_busy(rd_rst_busy),
        .rd_en(rd_en_i),
        .dout(dout_o),
        .data_valid(),
        .empty(empty_o),
        .almost_empty(),
        .prog_empty(),
        .underflow(underflow_o),
        .rd_data_count(),
        .injectsbiterr('0),
        .injectdbiterr('0),
        .sbiterr(),
        .dbiterr()
    );
    // End of xpm_fifo_sync_inst instantiation

    assign rst_busy_o = wr_rst_busy || rd_rst_busy;
    `else

    logic [LOG_DEPTH:0] waddr_q;
    logic [LOG_DEPTH:0] raddr_q;
    logic [WIDTH-1:0] mem [DEPTH-1:0];

    logic do_write, do_read;
    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            rst_busy_o  <= 1'b1;

            waddr_q     <= '0;
            raddr_q     <= '0;

            dout_o      <= '0;

            overflow_o  <= '0;
            underflow_o <= '0;
        end else begin
            rst_busy_o  <= '0;

            overflow_o  <= wr_en_i && full_o;
            underflow_o <= rd_en_i && empty_o;

            if (do_write) begin
                waddr_q <= waddr_q + (LOG_DEPTH+1)'(1);
                mem[(LOG_DEPTH)'(waddr_q)] <= din_i;
            end

            if (do_read) begin
                raddr_q <= raddr_q + (LOG_DEPTH+1)'(1);
                dout_o <= mem[(LOG_DEPTH)'(raddr_q)];
            end
        end

    end

    assign full_o  = (waddr_q ^ (LOG_DEPTH+1)'(1 << LOG_DEPTH)) == raddr_q;
    assign empty_o = waddr_q == raddr_q;
    always_comb begin
        do_write    = wr_en_i && !full_o;
        do_read     = rd_en_i && !empty_o;
    end
    `endif
endmodule

`default_nettype wire
