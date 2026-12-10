/* Patrick Chu (p96chu)

Top-level animation.

Mostly interconnection between animation-related modules.

Includes 3 clock domains: mem, sys, hdmi

*/


`include "definitions.sv"

`timescale 1ns / 1ps
`default_nettype none

module animation_top
    import definitions::*;
(
    // s_clk (200 MHz)
    input   wire        s_clk_i,
    input   wire        s_rst_i,

    // m_clk (100 MHz)
    input   wire        m_clk_i,
    input   wire        m_rst_i,
    input   wire        animation_display_input_i,
    input   wire        animation_start_i,
    input   wire        animation_nonlinear_i, // 1: nl interpolation, 0: linear

    output logic        memreq_en_o,
    output logic        memreq_we_o,
    output logic [23:0] memreq_addr_o,
    output logic [15:0] memreq_aux_o,
    output logic[127:0] memreq_din_o,
    output logic [15:0] memreq_sel_o,
    input   wire        memreq_busy_i,
    input   wire        memreq_ack_i,
    input   wire [15:0] memreq_aux_i,
    input   wire[127:0] memreq_dout_i,

    // h_clk (74.25 MHz)
    input   wire        h_clk_i,
    input   wire        h_rst_i,
    output logic        h_display_valid_o,

    input   wire        pixrgb_r_rd_en_i,
    output logic[127:0] pixrgb_r_dout_o,
    output logic        pixrgb_r_empty_o,

    output logic        s_jfa_seed_table_overflow_o,
    output logic        m_fifo_overflow_o,
    output logic        m_fifo_underflow_o,
    output logic        m_error_o
);

// all fifo !rst_busy before allowing animation_start_i to pass through
    logic m_s_fifo_rst_busy;
    logic m_h_fifo_rst_busy;
    logic m_m_fifo_rst_busy;
    assign m_m_fifo_rst_busy = m_destid_r_rst_busy ||
                               m_intpol_w_rst_busy ||
                               m_seedid_r_rst_busy ||
                               m_seedid_w_rst_busy ||
                               m_pixrgb_w_rst_busy ||
                               m_pixrgb_r_rst_busy ||
                               m_sddata_r_req_rst_busy ||
                               m_sddata_r_data_rst_busy;

    xpm_cdc_single_wrapper #(
        .SRC_INPUT_REG(1)
    ) s_fifo_rst_busy_cdc (
        .src_clk_i (s_clk_i),
        .src_data_i(s_seedid_r_rst_busy || s_seedid_w_rst_busy || s_pixrgb_w_rst_busy || s_sddata_r_req_rst_busy || s_sddata_r_data_rst_busy),
        .dst_clk_i (m_clk_i),
        .dst_data_o(m_s_fifo_rst_busy)
    );

    xpm_cdc_single_wrapper #(
        .SRC_INPUT_REG(1)
    ) h_fifo_rst_busy_cdc (
        .src_clk_i (h_clk_i),
        .src_data_i(h_pixrgb_r_rst_busy),
        .dst_clk_i (m_clk_i),
        .dst_data_o(m_h_fifo_rst_busy)
    );

// seed_table_overflow (LED debugging help)
    always_ff @(posedge s_clk_i) begin
        if (s_rst_i) begin
            s_jfa_seed_table_overflow_o <= '0;
        end else begin
            s_jfa_seed_table_overflow_o <= s_jfa_seed_table_overflow_o || jfa_seed_table_overflow;
        end
    end

// fifo_overflow/underflow (LED debugging help)
    logic s_fifo_overflow_q, s_fifo_underflow_q, m_s_fifo_overflow, m_s_fifo_underflow;
    logic m_fifo_overflow_q, m_fifo_underflow_q;
    logic h_fifo_overflow_q, h_fifo_underflow_q, m_h_fifo_overflow, m_h_fifo_underflow;
    assign m_fifo_overflow_o = m_s_fifo_overflow || m_fifo_overflow_q || m_h_fifo_overflow;
    assign m_fifo_underflow_o = m_s_fifo_underflow || m_fifo_underflow_q || m_h_fifo_underflow;

    xpm_cdc_single_wrapper #(
        .SRC_INPUT_REG(0)
    ) s_fifo_overflow_cdc (
        .src_clk_i (s_clk_i),
        .src_data_i(s_fifo_overflow_q),
        .dst_clk_i (m_clk_i),
        .dst_data_o(m_s_fifo_overflow)
    );
    xpm_cdc_single_wrapper #(
        .SRC_INPUT_REG(0)
    ) s_fifo_underflow_cdc (
        .src_clk_i (s_clk_i),
        .src_data_i(s_fifo_underflow_q),
        .dst_clk_i (m_clk_i),
        .dst_data_o(m_s_fifo_underflow)
    );

    xpm_cdc_single_wrapper #(
        .SRC_INPUT_REG(0)
    ) h_fifo_overflow_cdc (
        .src_clk_i (h_clk_i),
        .src_data_i(h_fifo_overflow_q),
        .dst_clk_i (m_clk_i),
        .dst_data_o(m_h_fifo_overflow)
    );
    xpm_cdc_single_wrapper #(
        .SRC_INPUT_REG(0)
    ) h_fifo_underflow_cdc (
        .src_clk_i (h_clk_i),
        .src_data_i(h_fifo_underflow_q),
        .dst_clk_i (m_clk_i),
        .dst_data_o(m_h_fifo_underflow)
    );

    always_ff @(posedge s_clk_i) begin
        if (s_rst_i) begin
            s_fifo_overflow_q   <= '0;
            s_fifo_underflow_q  <= '0;
        end else begin
            s_fifo_overflow_q   <= s_fifo_overflow_q || jfa_fifo_overflow || seedid_w_overflow || pixrgb_w_overflow || sddata_r_req_overflow;
            s_fifo_underflow_q  <= s_fifo_underflow_q || jfa_fifo_underflow || seedid_r_underflow || sddata_r_data_underflow;
        end
    end

    always_ff @(posedge m_clk_i) begin
        if (m_rst_i) begin
            m_fifo_overflow_q   <= '0;
            m_fifo_underflow_q  <= '0;
        end else begin
            m_fifo_overflow_q   <= m_fifo_overflow_q || destid_r_overflow || intpol_w_overflow || seedid_r_overflow || pixrgb_r_overflow || sddata_r_data_overflow;
            m_fifo_underflow_q  <= m_fifo_underflow_q || destid_r_underflow || intpol_w_underflow || seedid_w_underflow || pixrgb_w_underflow || sddata_r_req_underflow;
        end
    end

    always_ff @(posedge h_clk_i) begin
        if (h_rst_i) begin
            h_fifo_overflow_q   <= '0;
            h_fifo_underflow_q  <= '0;
        end else begin
            h_fifo_overflow_q   <= h_fifo_overflow_q;
            h_fifo_underflow_q  <= h_fifo_underflow_q || pixrgb_r_underflow;
        end
    end

// error (LED debugging help)
    logic s_error_q, m_s_error;
    logic m_error_q;
    assign m_error_o = m_s_error || m_error_q;
    xpm_cdc_single_wrapper #(
        .SRC_INPUT_REG(0)
    ) s_error_cdc (
        .src_clk_i (s_clk_i),
        .src_data_i(s_error_q),
        .dst_clk_i (m_clk_i),
        .dst_data_o(m_s_error)
    );

    always_ff @(posedge s_clk_i) begin
        if (s_rst_i) begin
            s_error_q   <= '0;
        end else begin
            s_error_q   <= s_error_q || jfa_error;
        end
    end

    always_ff @(posedge m_clk_i) begin
        if (m_rst_i) begin
            m_error_q   <= '0;
        end else begin
            m_error_q   <= m_error_q || animation_schedule_error || m_new_tile_offset_error;
        end
    end

// animation_schedule
    logic animation_restart;
    logic animation_new_frame;
    logic animation_schedule_error;
    animation_schedule schedule (
        .clk_i(m_clk_i),
        .rst_i(m_rst_i),
        .fifo_rst_busy_i(m_s_fifo_rst_busy || m_h_fifo_rst_busy || m_m_fifo_rst_busy),

        .animation_display_input_i(animation_display_input_i),
        .animation_start_i        (animation_start_i),

        .display_valid_o      (m_display_valid),
        .animation_restart_o  (animation_restart),
        .animation_new_frame_o(animation_new_frame),

        .memreq_en_o,
        .memreq_we_o,
        .memreq_addr_o,
        .memreq_aux_o,
        .memreq_din_o,
        .memreq_sel_o,
        .memreq_busy_i,
        .memreq_ack_i,
        .memreq_aux_i,
        .memreq_dout_i,

        .destid_r_wr_en_o     (destid_r_wr_en),
        .destid_r_din_o       (destid_r_din),
        .destid_r_prog_empty_i(destid_r_prog_empty),

        .intpol_w_rd_en_o    (intpol_w_rd_en),
        .intpol_w_dout_i     (intpol_w_dout),
        .intpol_w_prog_full_i(intpol_w_prog_full),

        .new_tile_r_i(m_new_tile_r),
        .new_tile_v_o(m_new_tile_v),
        .offset_x_o  (m_offset_x),
        .offset_y_o  (m_offset_y),

        .seedid_r_align_offset_o(seedid_r_align_offset),
        .seedid_r_align_wr_en_o (seedid_r_align_wr_en),
        .seedid_r_align_din_o   (seedid_r_align_din),

        .sddata_r_req_empty_i (sddata_r_req_empty),
        .sddata_r_req_rd_en_o (sddata_r_req_rd_en),
        .sddata_r_req_dout_i  (sddata_r_req_dout),

        .sddata_r_data_wr_en_o(sddata_r_data_wr_en),
        .sddata_r_data_din_o  (sddata_r_data_din),

        .seedid_w_rd_en_o    (seedid_w_rd_en),
        .seedid_w_dout_i     (seedid_w_dout),
        .seedid_w_prog_full_i(!seedid_w_prog_empty),

        .pixrgb_w_rd_en_o    (pixrgb_w_rd_en),
        .pixrgb_w_dout_i     (pixrgb_w_dout),
        .pixrgb_w_prog_full_i(!pixrgb_w_prog_empty),

        .pixrgb_r_wr_en_o     (pixrgb_r_wr_en),
        .pixrgb_r_din_o       (pixrgb_r_din),
        .pixrgb_r_prog_empty_i(!pixrgb_r_prog_full),

        .error_o(animation_schedule_error)
    );

// display_valid_cdc
    logic m_display_valid;
    xpm_cdc_single_wrapper #(
        .SRC_INPUT_REG(1)
    ) display_valid_cdc (
        .src_clk_i (m_clk_i),
        .src_data_i(m_display_valid),
        .dst_clk_i (h_clk_i),
        .dst_data_o(h_display_valid_o)
    );

// seedid_r_align
    logic  [2:0] seedid_r_align_offset;
    logic        seedid_r_align_wr_en;
    logic[127:0] seedid_r_align_din;
    animation_seed_align seedid_r_align (
        .clk_i         (m_clk_i),
        .rst_i         (m_rst_i),

        .offset_i      (seedid_r_align_offset),

        .wr_en_i       (seedid_r_align_wr_en),
        .din_i         (seedid_r_align_din),

        .align_word_v_o(seedid_r_wr_en),
        .align_word_o  (seedid_r_din)
    );



// interpolator pipeline
    logic      m_destid_r_rst_busy;
    logic        destid_r_wr_en;
    logic[127:0] destid_r_din;
    logic        destid_r_rd_en;
    logic [15:0] destid_r_dout;
    logic        destid_r_empty;
    logic        destid_r_prog_empty;
    logic        destid_r_overflow;
    logic        destid_r_underflow;
    xpm_fifo_sync_asym_wrapper #(
        .WR_DEPTH(512),
        .WR_WIDTH(128),
        .RD_WIDTH(16),

        .PROG_EMPTY_EN    (1),
        .PROG_EMPTY_THRESH(512),
        .PROG_FULL_EN     (0)
        // .PROG_FULL_THRESH ()
    ) destid_r_fifo (
        .clk_i       (m_clk_i),
        .rst_i       (m_rst_i),
        .rst_busy_o  (m_destid_r_rst_busy),

        .wr_en_i     (destid_r_wr_en),
        .din_i       (destid_r_din),
        .rd_en_i     (destid_r_rd_en),
        .dout_o      (destid_r_dout),

        .full_o      (),
        .empty_o     (destid_r_empty),

        .prog_full_o (),
        .prog_empty_o(destid_r_prog_empty),

        .overflow_o  (destid_r_overflow),
        .underflow_o (destid_r_underflow)
    );

    nl_interpolator #(
        .STEPS(ANIMATION_STEPS)
    ) animation_interpolator (
        .clk        (m_clk_i),
        .rst        (m_rst_i),
        .start_anim (animation_restart),
        .start_frame(animation_new_frame),
        .nonlinear  (animation_nonlinear_i),
        .last_frame (),

        .d_out      (destid_r_dout),
        .empty      (destid_r_empty),
        .rd_en      (destid_r_rd_en),

        .d_in       (intpol_w_din[30:0]),
        .wr_en      (intpol_w_wr_en),
        .full       (intpol_w_full)
    );

    logic      m_intpol_w_rst_busy;
    logic        intpol_w_wr_en;
    logic [31:0] intpol_w_din;
    logic        intpol_w_rd_en;
    logic [63:0] intpol_w_dout;
    logic        intpol_w_full;
    logic        intpol_w_prog_full;
    logic        intpol_w_overflow;
    logic        intpol_w_underflow;
    xpm_fifo_sync_asym_wrapper #(
        .WR_DEPTH(1024),
        .WR_WIDTH(32),
        .RD_WIDTH(64),

        .PROG_EMPTY_EN    (0),
        // .PROG_EMPTY_THRESH(),
        .PROG_FULL_EN     (1),
        .PROG_FULL_THRESH (640)
    ) intpol_w_fifo (
        .clk_i       (m_clk_i),
        .rst_i       (m_rst_i),
        .rst_busy_o  (m_intpol_w_rst_busy),

        .wr_en_i     (intpol_w_wr_en),
        .din_i       (intpol_w_din),
        .rd_en_i     (intpol_w_rd_en),
        .dout_o      (intpol_w_dout),

        .full_o      (intpol_w_full),
        .empty_o     (),

        .prog_full_o (intpol_w_prog_full),
        .prog_empty_o(),

        .overflow_o  (intpol_w_overflow),
        .underflow_o (intpol_w_underflow)
    );
    // end interpolator pipeline



// jfa pipeline
    logic jfa_seed_table_overflow;
    logic jfa_fifo_overflow;
    logic jfa_fifo_underflow;
    logic jfa_error;
    jfa_top jfa (
        .clk_i(s_clk_i),
        .rst_i(s_rst_i),

        .new_tile_v_i(s_new_tile_v),
        .offset_x_i  (s_offset_x),
        .offset_y_i  (s_offset_y),
        .new_tile_r_o(s_new_tile_r),

        .prefetch_empty_i(seedid_r_empty),
        .prefetch_dout_i (seedid_r_dout),
        .prefetch_rd_en_o(seedid_r_rd_en),

        .miss_req_v_o    (sddata_r_req_v),
        .miss_req_r_i   (!sddata_r_req_full),
        .miss_seed_o     (sddata_r_req_din),

        .miss_data_v_i  (!sddata_r_data_empty),
        .miss_data_r_o   (sddata_r_data_r),
        .miss_data_seed_i(sddata_r_data_dout[15:0]),
        .miss_data_i     (sddata_r_data_dout[70:16]),

        .seed_word_empty_i(s_seedid_w_empty),
        .seed_word_v_o    (seedid_w_wr_en),
        .seed_word_o      (seedid_w_din),

        .rgb_word_empty_i(s_pixrgb_w_empty),
        .rgb_word_v_o    (pixrgb_w_wr_en),
        .rgb_word_o      (pixrgb_w_din),

        .overflow_o(jfa_seed_table_overflow),
        .error_o   (jfa_error),

        .fifo_overflow_o (jfa_fifo_overflow),
        .fifo_underflow_o(jfa_fifo_underflow)
    );

// new_tile_offset_cdc
    logic        m_new_tile_v;
    logic [10:0] m_offset_x;
    logic  [9:0] m_offset_y;
    logic        m_new_tile_offset_error;
    logic        s_new_tile_v;
    logic [10:0] s_offset_x;
    logic  [9:0] s_offset_y;
    xpm_cdc_handshake_wrapper #(
        .WIDTH(21)
    ) new_tile_offset_cdc (
        .src_clk_i   (m_clk_i),
        .src_rst_i   (m_rst_i),
        .src_data_v_i(m_new_tile_v),
        .src_data_i  ({m_offset_x, m_offset_y}),
        .src_error_o (m_new_tile_offset_error),

        .dst_clk_i   (s_clk_i),
        .dst_data_v_o(s_new_tile_v),
        .dst_data_o  ({s_offset_x, s_offset_y})
    );

// new_tile_r_cdc
    logic s_new_tile_r;
    logic m_new_tile_r;
    xpm_cdc_single_wrapper #(
        .SRC_INPUT_REG(1)
    ) new_tile_r_cdc (
        .src_clk_i (s_clk_i),
        .src_data_i(s_new_tile_r),
        .dst_clk_i (m_clk_i),
        .dst_data_o(m_new_tile_r)
    );

// seedid_r_fifo
    logic      m_seedid_r_rst_busy;
    logic      s_seedid_r_rst_busy;
    logic        seedid_r_wr_en;
    logic[127:0] seedid_r_din;
    logic        seedid_r_rd_en;
    logic [15:0] seedid_r_dout;
    logic        seedid_r_empty;
    logic        seedid_r_overflow;
    logic        seedid_r_underflow;
    xpm_fifo_async_wrapper #(
        .WR_DEPTH(1024),
        .WR_WIDTH(128),
        .RD_WIDTH(16),

        .PROG_EMPTY_EN    (0),
        // .PROG_EMPTY_THRESH(),
        .PROG_FULL_EN     (0)
        // .PROG_FULL_THRESH ()
    ) seedid_r_fifo (
        .wr_clk_i     (m_clk_i),
        .wr_rst_i     (m_rst_i),
        .wr_rst_busy_o(m_seedid_r_rst_busy),

        .rd_clk_i     (s_clk_i),
        .rd_rst_busy_o(s_seedid_r_rst_busy),

        .wr_en_i      (seedid_r_wr_en),
        .din_i        (seedid_r_din),
        .rd_en_i      (seedid_r_rd_en),
        .dout_o       (seedid_r_dout),

        .full_o       (),
        .empty_o      (seedid_r_empty),

        .prog_full_o  (),
        .prog_empty_o (),

        .overflow_o   (seedid_r_overflow),
        .underflow_o  (seedid_r_underflow)
    );

// sddata_r_req_fifo
    logic      s_sddata_r_req_rst_busy;
    logic      m_sddata_r_req_rst_busy;
    logic        sddata_r_req_v;
    logic        sddata_r_req_wr_en;
    logic [15:0] sddata_r_req_din;
    logic        sddata_r_req_rd_en;
    logic [15:0] sddata_r_req_dout;
    logic        sddata_r_req_full;
    logic        sddata_r_req_empty;
    logic        sddata_r_req_overflow;
    logic        sddata_r_req_underflow;
    xpm_fifo_async_wrapper #(
        .FIFO_MEMORY_TYPE("auto"),

        .WR_DEPTH(16),
        .WR_WIDTH(16),
        .RD_WIDTH(16),

        .PROG_EMPTY_EN    (0),
        // .PROG_EMPTY_THRESH(),
        .PROG_FULL_EN     (0)
        // .PROG_FULL_THRESH ()
    ) sddata_r_req_fifo (
        .wr_clk_i     (s_clk_i),
        .wr_rst_i     (s_rst_i),
        .wr_rst_busy_o(s_sddata_r_req_rst_busy),

        .rd_clk_i     (m_clk_i),
        .rd_rst_busy_o(m_sddata_r_req_rst_busy),

        .wr_en_i      (sddata_r_req_v && !sddata_r_req_full),
        .din_i        (sddata_r_req_din),
        .rd_en_i      (sddata_r_req_rd_en),
        .dout_o       (sddata_r_req_dout),

        .full_o       (sddata_r_req_full),
        .empty_o      (sddata_r_req_empty),

        .prog_full_o  (),
        .prog_empty_o (),

        .overflow_o   (sddata_r_req_overflow),
        .underflow_o  (sddata_r_req_underflow)
    );

// sddata_r_data_fifo
    logic      m_sddata_r_data_rst_busy;
    logic      s_sddata_r_data_rst_busy;
    logic        sddata_r_data_wr_en;
    logic [70:0] sddata_r_data_din;
    logic        sddata_r_data_r;
    logic        sddata_r_data_rd_en;
    logic [70:0] sddata_r_data_dout;
    logic        sddata_r_data_full;
    logic        sddata_r_data_empty;
    logic        sddata_r_data_overflow;
    logic        sddata_r_data_underflow;
    xpm_fifo_async_wrapper #(
        .FIFO_MEMORY_TYPE("auto"),

        .WR_DEPTH(32),
        .WR_WIDTH(71),
        .RD_WIDTH(71),

        .PROG_EMPTY_EN    (0),
        // .PROG_EMPTY_THRESH(),
        .PROG_FULL_EN     (0)
        // .PROG_FULL_THRESH ()
    ) sddata_r_data_fifo (
        .wr_clk_i     (m_clk_i),
        .wr_rst_i     (m_rst_i),
        .wr_rst_busy_o(m_sddata_r_data_rst_busy),

        .rd_clk_i     (s_clk_i),
        .rd_rst_busy_o(s_sddata_r_data_rst_busy),

        .wr_en_i      (sddata_r_data_wr_en),
        .din_i        (sddata_r_data_din),
        .rd_en_i      (sddata_r_data_r && !sddata_r_data_empty),
        .dout_o       (sddata_r_data_dout),

        .full_o       (sddata_r_data_full),
        .empty_o      (sddata_r_data_empty),

        .prog_full_o  (),
        .prog_empty_o (),

        .overflow_o   (sddata_r_data_overflow),
        .underflow_o  (sddata_r_data_underflow)
    );

    // end jfa pipeline

// seedid_w_fifo
    logic      m_seedid_w_rst_busy;
    logic      s_seedid_w_rst_busy;
    logic        seedid_w_wr_en;
    logic[127:0] seedid_w_din;
    logic        seedid_w_rd_en;
    logic[127:0] seedid_w_dout;
    logic      m_seedid_w_empty;
    logic        seedid_w_prog_empty;
    logic        seedid_w_overflow;
    logic        seedid_w_underflow;
    xpm_fifo_async_wrapper #(
        .WR_DEPTH(512),
        .WR_WIDTH(128),
        .RD_WIDTH(128),

        .PROG_EMPTY_EN    (1),
        .PROG_EMPTY_THRESH(349),
        .PROG_FULL_EN     (0)
        // .PROG_FULL_THRESH ()
    ) seedid_w_fifo (
        .wr_clk_i     (s_clk_i),
        .wr_rst_i     (s_rst_i),
        .wr_rst_busy_o(s_seedid_w_rst_busy),

        .rd_clk_i     (m_clk_i),
        .rd_rst_busy_o(m_seedid_w_rst_busy),

        .wr_en_i      (seedid_w_wr_en),
        .din_i        (seedid_w_din),
        .rd_en_i      (seedid_w_rd_en),
        .dout_o       (seedid_w_dout),

        .full_o       (),
        .empty_o      (m_seedid_w_empty),

        .prog_full_o  (),
        .prog_empty_o (seedid_w_prog_empty),

        .overflow_o   (seedid_w_overflow),
        .underflow_o  (seedid_w_underflow)
    );

    logic s_seedid_w_empty;
    xpm_cdc_single_wrapper #(
        .SRC_INPUT_REG(0)
    ) m_seedid_w_empty_cdc (
        .src_clk_i (m_clk_i),
        .src_data_i(m_seedid_w_empty),
        .dst_clk_i (s_clk_i),
        .dst_data_o(s_seedid_w_empty)
    );

// pixrgb_w_fifo
    logic      m_pixrgb_w_rst_busy;
    logic      s_pixrgb_w_rst_busy;
    logic        pixrgb_w_wr_en;
    logic[127:0] pixrgb_w_din;
    logic        pixrgb_w_rd_en;
    logic[127:0] pixrgb_w_dout;
    logic      m_pixrgb_w_empty;
    logic        pixrgb_w_prog_empty;
    logic        pixrgb_w_overflow;
    logic        pixrgb_w_underflow;
    xpm_fifo_async_wrapper #(
        .WR_DEPTH(512),
        .WR_WIDTH(128),
        .RD_WIDTH(128),

        .PROG_EMPTY_EN    (1),
        .PROG_EMPTY_THRESH(499),
        .PROG_FULL_EN     (0)
        // .PROG_FULL_THRESH ()
    ) pixrgb_w_fifo (
        .wr_clk_i     (s_clk_i),
        .wr_rst_i     (s_rst_i),
        .wr_rst_busy_o(s_pixrgb_w_rst_busy),

        .rd_clk_i     (m_clk_i),
        .rd_rst_busy_o(m_pixrgb_w_rst_busy),

        .wr_en_i      (pixrgb_w_wr_en),
        .din_i        (pixrgb_w_din),
        .rd_en_i      (pixrgb_w_rd_en),
        .dout_o       (pixrgb_w_dout),

        .full_o       (),
        .empty_o      (m_pixrgb_w_empty),

        .prog_full_o  (),
        .prog_empty_o (pixrgb_w_prog_empty),

        .overflow_o   (pixrgb_w_overflow),
        .underflow_o  (pixrgb_w_underflow)
    );

    logic s_pixrgb_w_empty;
    xpm_cdc_single_wrapper #(
        .SRC_INPUT_REG(0)
    ) m_pixrgb_w_empty_cdc (
        .src_clk_i (m_clk_i),
        .src_data_i(m_pixrgb_w_empty),
        .dst_clk_i (s_clk_i),
        .dst_data_o(s_pixrgb_w_empty)
    );



// pixrgb_r_fifo
    logic      m_pixrgb_r_rst_busy;
    logic      h_pixrgb_r_rst_busy;
    logic        pixrgb_r_wr_en;
    logic[127:0] pixrgb_r_din;
    logic        pixrgb_r_prog_full;
    logic        pixrgb_r_overflow;
    logic        pixrgb_r_underflow;
    xpm_fifo_async_wrapper #(
        .WR_DEPTH(512),
        .WR_WIDTH(128),
        .RD_WIDTH(128),

        .PROG_EMPTY_EN    (0),
        // .PROG_EMPTY_THRESH(),
        .PROG_FULL_EN     (1),
        .PROG_FULL_THRESH (225)
    ) pixrgb_r_fifo (
        .wr_clk_i     (m_clk_i),
        .wr_rst_i     (m_rst_i),
        .wr_rst_busy_o(m_pixrgb_r_rst_busy),

        .rd_clk_i     (h_clk_i),
        .rd_rst_busy_o(h_pixrgb_r_rst_busy),

        .wr_en_i      (pixrgb_r_wr_en),
        .din_i        (pixrgb_r_din),
        .rd_en_i      (pixrgb_r_rd_en_i),
        .dout_o       (pixrgb_r_dout_o),

        .full_o       (),
        .empty_o      (pixrgb_r_empty_o),

        .prog_full_o  (pixrgb_r_prog_full),
        .prog_empty_o (),

        .overflow_o   (pixrgb_r_overflow),
        .underflow_o  (pixrgb_r_underflow)
    );


endmodule

`default_nettype wire
