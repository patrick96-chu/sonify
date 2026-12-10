/* Patrick Chu (p96chu)

Animation scheduler: schedules, generates memory accesses.

Assumes FWFT on write FIFOs. On burst operations, assume there is always enough capacity in destination FIFO / data to write
Everything in here lives on mem clk (100 MHz)
*/

`include "definitions.sv"

`timescale 1ns / 1ps
`default_nettype none

module animation_schedule
    import definitions::*;
(
    input   wire        clk_i,
    input   wire        rst_i,
    input   wire        fifo_rst_busy_i,

    input   wire        animation_display_input_i,      // hold high to allow hdmi reads without advancing frames
    input   wire        animation_start_i,              // pulse to begin full animation

    output logic        display_valid_o,                // exists at least a valid framebuffer to read from
    output logic        animation_restart_o,            // reset for interpolator
    output logic        animation_new_frame_o,          // advance interpolator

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

    output logic        destid_r_wr_en_o,
    output logic[127:0] destid_r_din_o,
    input   wire        destid_r_prog_empty_i,

    output logic        intpol_w_rd_en_o,
    input   wire [63:0] intpol_w_dout_i,
    input   wire        intpol_w_prog_full_i,

    input   wire        new_tile_r_i,
    output logic        new_tile_v_o,
    output logic [10:0] offset_x_o,
    output logic  [9:0] offset_y_o,

    output logic  [2:0] seedid_r_align_offset_o,
    output logic        seedid_r_align_wr_en_o,
    output logic[127:0] seedid_r_align_din_o,

    input   wire        sddata_r_req_empty_i,
    output logic        sddata_r_req_rd_en_o,
    input   wire [15:0] sddata_r_req_dout_i,

    output logic        sddata_r_data_wr_en_o,
    output logic [70:0] sddata_r_data_din_o,

    output logic        seedid_w_rd_en_o,
    input   wire[127:0] seedid_w_dout_i,
    input   wire        seedid_w_prog_full_i,

    output logic        pixrgb_w_rd_en_o,
    input   wire[127:0] pixrgb_w_dout_i,
    input   wire        pixrgb_w_prog_full_i,

    output logic        pixrgb_r_wr_en_o,
    output logic[127:0] pixrgb_r_din_o,
    input   wire        pixrgb_r_prog_empty_i,

    output logic        error_o
);

    typedef enum logic [1:0] {FRAME_IDLE, FRAME_INTPOL, FRAME_JFA, FRAME_READY} frame_s;
    typedef enum logic [2:0] {MEM_IDLE, DESTID_R, INTPOL_W, SEEDID_R, SDDATA_R, SEEDID_W, PIXRGB_W, PIXRGB_R} mem_s;

    logic animation_start_q, animation_start_d; // wait until end of read hdmi frame
    logic first_animation_q, first_animation_d; // indicates whether hdmi is reading from FIFO
    logic first_frame_q, first_frame_d;
    logic active_mem_q, active_mem_d; // which memory writing to (A = 0, B = 1)
    frame_s frame_state_q, frame_state_d;
    mem_s mem_state_q, mem_state_d;
    logic busy_q, busy_d;

    logic memreq_send_a;
    assign memreq_send_a = memreq_en_o && !memreq_busy_i;

    logic req_pixrgb_r, req_intpol_w, req_destid_r, req_sddata_r, req_seedid_w, req_pixrgb_w, req_seedid_r;
    assign req_pixrgb_r = !first_animation_q && pixrgb_r_prog_empty_i  && (pixrgb_r_brst_cnt_q < 10'd720);
    assign req_intpol_w = (frame_state_q == FRAME_INTPOL) && intpol_w_prog_full_i && (intpol_w_brst_offset_q < 15'd28800);
    assign req_destid_r = (frame_state_q == FRAME_INTPOL) && destid_r_prog_empty_i && (destid_r_brst_offset_q < 13'd7200);
    assign req_sddata_r = (frame_state_q == FRAME_JFA) && !sddata_r_req_empty_i;
    assign req_seedid_w = (frame_state_q == FRAME_JFA) && seedid_w_prog_full_i && (seedid_w_tile_y_q < 10'd750);
    assign req_pixrgb_w = (frame_state_q == FRAME_JFA) && pixrgb_w_prog_full_i && (pixrgb_w_tile_y_q < 10'd750);
    assign req_seedid_r = (frame_state_q == FRAME_JFA) && new_tile_r_i && (seedid_r_tile_y_q < 10'd750);


    // generic burst counters, increment 1
    localparam int BRST_CNT_WIDTH = 10;
    logic [BRST_CNT_WIDTH-1:0] burst_recv_cnt_q, burst_recv_cnt_d;
    logic [BRST_CNT_WIDTH-1:0] burst_send_cnt_q, burst_send_cnt_d;

    // DESTID_R pattern: bursts of 400 words (10 rows), 18 bursts for 1 frame
    localparam int DESTID_R_WORD_MAX = 400;
    logic [12:0] destid_r_brst_offset_q, destid_r_brst_offset_d;    // increment 400, max 7200

    assign destid_r_din_o           = memreq_dout_i;

    // INTPOL_W pattern: bursts of 320 words (2 rows), 90 bursts for 1 frame
    localparam int INTPOL_W_WORD_MAX = 320;
    logic [14:0] intpol_w_brst_offset_q, intpol_w_brst_offset_d;    // increment 320, max 28800

    // SEEDID_R pattern: bursts of 8-9 x 64 words (1 tile)
    localparam int SEEDID_R_WORD_MAX = 576;
    logic         [3:0] seedid_r_word_cnt_q, seedid_r_word_cnt_d;   // increment 1, min 0, max 9
    logic signed [11:0] seedid_r_tile_x_q,   seedid_r_tile_x_d;     // increment 50, min -7, max 1293, lower bits used for aligner
    logic signed  [6:0] seedid_r_row_cnt_q,  seedid_r_row_cnt_d;    // increment 1, min -7, max 57
    logic         [9:0] seedid_r_tile_y_q,   seedid_r_tile_y_d;     // increment 50, max 750
    logic signed  [8:0] seedid_r_send_x;
    logic signed [10:0] seedid_r_send_y;
    logic        [15:0] seedid_r_init_seed, seedid_r_init_row;
    logic               seedid_r_send_in_frame, seedid_r_padding_a, seedid_r_init_a;

    assign offset_x_o               = 11'(seedid_r_tile_x_q + 12'sd7);
    assign offset_y_o               = 10'(seedid_r_tile_y_q);
    assign seedid_r_send_x          = $signed(seedid_r_tile_x_q[11:3]) + $signed({1'b0, 8'(seedid_r_word_cnt_q)});
    assign seedid_r_send_y          = $signed({1'b0, seedid_r_tile_y_q}) + 11'(seedid_r_row_cnt_q);
    assign seedid_r_init_row        = 16'(seedid_r_send_y) >> 2;
    assign seedid_r_init_seed       = (seedid_r_init_row << 8) + (seedid_r_init_row << 6) + (16'(seedid_r_send_x) << 1); // * 320 as shifts (DSP too slow)
    assign seedid_r_send_in_frame   = (seedid_r_send_x >= 9'sd0) && (seedid_r_send_x < 9'sd160) && (seedid_r_send_y >= 11'sd0) && (seedid_r_send_y < 11'sd720);
    assign seedid_r_padding_a       = (burst_send_cnt_q < BRST_CNT_WIDTH'(SEEDID_R_WORD_MAX)) && !seedid_r_send_in_frame && (burst_recv_cnt_q == burst_send_cnt_q);
    assign seedid_r_init_a          = (burst_send_cnt_q < BRST_CNT_WIDTH'(SEEDID_R_WORD_MAX)) && seedid_r_send_in_frame && (burst_recv_cnt_q == burst_send_cnt_q) && first_frame_q;
    assign seedid_r_align_offset_o  = -seedid_r_tile_x_q[2:0];
    assign seedid_r_align_din_o     = memreq_ack_i ? memreq_dout_i : (seedid_r_send_in_frame ? {{4{seedid_r_init_seed + 16'd1}}, {4{seedid_r_init_seed}}} : {8{16'hFFFF}});

    // SDDATA_R pattern: drain whatever is in fifo, up to 16 entries
    localparam int SDDATA_R_WORD_MAX = 16;
    assign sddata_r_data_din_o      = {(memreq_aux_i[0] ? {memreq_dout_i[119:96], memreq_dout_i[94:64]} : {memreq_dout_i[55:32], memreq_dout_i[30:0]}), memreq_aux_i};

    // SEEDID_W pattern: bursts of 7 x 50 words (1 tile)
    localparam int SEEDID_W_WORD_MAX = 350;
    logic  [2:0] seedid_w_word_cnt_q, seedid_w_word_cnt_d;          // increment 1, min 0, max 7
    logic [10:0] seedid_w_tile_x_q,   seedid_w_tile_x_d;            // increment 50, min 0, max 1300, lower bits used for write masking
    logic  [5:0] seedid_w_row_cnt_q,  seedid_w_row_cnt_d;           // increment 1, min 0, max 50
    logic  [9:0] seedid_w_tile_y_q,   seedid_w_tile_y_d;            // increment 50, max 750
    logic  [7:0] seedid_w_send_x;
    logic  [9:0] seedid_w_send_y;
    logic        seedid_w_send_in_frame, seedid_w_padding_a;

    assign seedid_w_send_x          = seedid_w_tile_x_q[10:3] + 8'(seedid_w_word_cnt_q);
    assign seedid_w_send_y          = seedid_w_tile_y_q + 10'(seedid_w_row_cnt_q);
    assign seedid_w_send_in_frame   = (seedid_w_send_x < 8'd160) && (seedid_w_send_y < 10'd720);
    assign seedid_w_padding_a       = (burst_send_cnt_q < BRST_CNT_WIDTH'(SEEDID_W_WORD_MAX)) && !seedid_w_send_in_frame && !memreq_ack_i;

    // PIXRGB_W pattern: bursts of 10 x 50 words (1 tile)
    localparam int PIXRGB_W_WORD_MAX = 500;
    logic  [3:0] pixrgb_w_word_cnt_q, pixrgb_w_word_cnt_d;          // increment 1, min 0, max 10
    logic  [7:0] pixrgb_w_tile_x_q,   pixrgb_w_tile_x_d;            // increment 5, min 0, max 260
    logic  [5:0] pixrgb_w_row_cnt_q,  pixrgb_w_row_cnt_d;           // increment 1, min 0, max 50
    logic  [9:0] pixrgb_w_tile_y_q,   pixrgb_w_tile_y_d;            // increment 50, max 750
    logic  [8:0] pixrgb_w_send_x;
    logic  [9:0] pixrgb_w_send_y;
    logic        pixrgb_w_send_in_frame, pixrgb_w_padding_a;

    assign pixrgb_w_send_x          = pixrgb_w_tile_x_q + 8'(pixrgb_w_word_cnt_q);
    assign pixrgb_w_send_y          = pixrgb_w_tile_y_q + 10'(pixrgb_w_row_cnt_q);
    assign pixrgb_w_send_in_frame   = (pixrgb_w_send_x < 9'd256) && (pixrgb_w_send_y < 10'd720);
    assign pixrgb_w_padding_a       = (burst_send_cnt_q < BRST_CNT_WIDTH'(PIXRGB_W_WORD_MAX)) && !pixrgb_w_send_in_frame && !memreq_ack_i;
    assign pixrgb_r_din_o           = memreq_dout_i;

    // PIXRGB_R pattern: bursts of 256 words (1 rows), 720 bursts for 1 frame
    localparam int PIXRGB_R_WORD_MAX = 256;
    logic  [9:0] pixrgb_r_brst_cnt_q, pixrgb_r_brst_cnt_d;    // increment 1, max 720

    always_ff @(posedge clk_i) begin
        animation_start_q       <= rst_i ? '0 : animation_start_d;
        first_animation_q       <= rst_i ? 1'b1 : first_animation_d;
        first_frame_q           <= rst_i ? '0 : first_frame_d;
        active_mem_q            <= rst_i ? '0 : active_mem_d;
        frame_state_q           <= rst_i ? FRAME_IDLE : frame_state_d;
        mem_state_q             <= rst_i ? MEM_IDLE : mem_state_d;
        busy_q                  <= rst_i ? '0 : busy_d;


        burst_recv_cnt_q        <= rst_i ? '0 : burst_recv_cnt_d;
        burst_send_cnt_q        <= rst_i ? '0 : burst_send_cnt_d;

        destid_r_brst_offset_q  <= rst_i ? '0 : destid_r_brst_offset_d;

        intpol_w_brst_offset_q  <= rst_i ? '0 : intpol_w_brst_offset_d;

        seedid_r_word_cnt_q     <= rst_i ? '0 : seedid_r_word_cnt_d;
        seedid_r_tile_x_q       <= rst_i ? -12'sd7 : seedid_r_tile_x_d;
        seedid_r_row_cnt_q      <= rst_i ? -7'sd7 : seedid_r_row_cnt_d;
        seedid_r_tile_y_q       <= rst_i ? '0 : seedid_r_tile_y_d;

        seedid_w_word_cnt_q     <= rst_i ? '0 : seedid_w_word_cnt_d;
        seedid_w_tile_x_q       <= rst_i ? '0 : seedid_w_tile_x_d;
        seedid_w_row_cnt_q      <= rst_i ? '0 : seedid_w_row_cnt_d;
        seedid_w_tile_y_q       <= rst_i ? '0 : seedid_w_tile_y_d;

        pixrgb_w_word_cnt_q     <= rst_i ? '0 : pixrgb_w_word_cnt_d;
        pixrgb_w_tile_x_q       <= rst_i ? '0 : pixrgb_w_tile_x_d;
        pixrgb_w_row_cnt_q      <= rst_i ? '0 : pixrgb_w_row_cnt_d;
        pixrgb_w_tile_y_q       <= rst_i ? '0 : pixrgb_w_tile_y_d;

        pixrgb_r_brst_cnt_q     <= rst_i ? '0 : pixrgb_r_brst_cnt_d;
    end

    always_comb begin
        animation_start_d       = animation_start_q || animation_start_i;
        animation_restart_o     = '0;
        first_animation_d       = first_animation_q;
        display_valid_o         = !first_animation_q;
        first_frame_d           = first_frame_q;
        animation_new_frame_o   = '0;
        active_mem_d            = active_mem_q;
        frame_state_d           = frame_state_q;
        mem_state_d             = mem_state_q;
        busy_d                  = busy_q;

        memreq_en_o             = '0;
        memreq_we_o             = '0;
        memreq_addr_o           = '0;
        memreq_aux_o            = '0;
        memreq_din_o            = '0;
        memreq_sel_o            = 16'hFFFF;


        burst_recv_cnt_d        = burst_recv_cnt_q;
        burst_send_cnt_d        = burst_send_cnt_q;

        destid_r_brst_offset_d  = destid_r_brst_offset_q;
        destid_r_wr_en_o        = '0;

        intpol_w_brst_offset_d  = intpol_w_brst_offset_q;
        intpol_w_rd_en_o        = '0;

        new_tile_v_o            = '0;

        seedid_r_word_cnt_d     = seedid_r_word_cnt_q;
        seedid_r_tile_x_d       = seedid_r_tile_x_q;
        seedid_r_row_cnt_d      = seedid_r_row_cnt_q;
        seedid_r_tile_y_d       = seedid_r_tile_y_q;
        seedid_r_align_wr_en_o  = '0;

        sddata_r_req_rd_en_o    = '0;
        sddata_r_data_wr_en_o   = '0;

        seedid_w_word_cnt_d     = seedid_w_word_cnt_q;
        seedid_w_tile_x_d       = seedid_w_tile_x_q;
        seedid_w_row_cnt_d      = seedid_w_row_cnt_q;
        seedid_w_tile_y_d       = seedid_w_tile_y_q;
        seedid_w_rd_en_o        = '0;

        pixrgb_w_word_cnt_d     = pixrgb_w_word_cnt_q;
        pixrgb_w_tile_x_d       = pixrgb_w_tile_x_q;
        pixrgb_w_row_cnt_d      = pixrgb_w_row_cnt_q;
        pixrgb_w_tile_y_d       = pixrgb_w_tile_y_q;
        pixrgb_w_rd_en_o        = '0;

        pixrgb_r_brst_cnt_d     = pixrgb_r_brst_cnt_q;
        pixrgb_r_wr_en_o        = '0;

        if (busy_q) begin
            case (mem_state_q)
                DESTID_R: begin
                    memreq_en_o   = burst_send_cnt_q < BRST_CNT_WIDTH'(DESTID_R_WORD_MAX);
                    memreq_we_o   = '0;
                    memreq_addr_o = DESTID_ADDR_OFFSET + 24'(destid_r_brst_offset_q) + 24'(burst_send_cnt_q);

                    if (memreq_send_a) begin
                        burst_send_cnt_d = burst_send_cnt_q + BRST_CNT_WIDTH'(1);
                    end

                    if (memreq_ack_i) begin
                        destid_r_wr_en_o = 1'b1;

                        burst_recv_cnt_d = burst_recv_cnt_q + BRST_CNT_WIDTH'(1);
                        if (burst_recv_cnt_q == BRST_CNT_WIDTH'(DESTID_R_WORD_MAX - 1)) begin
                            destid_r_brst_offset_d = destid_r_brst_offset_q + 12'(DESTID_R_WORD_MAX);
                            busy_d = '0;
                        end
                    end
                end

                INTPOL_W: begin
                    memreq_en_o   = burst_send_cnt_q < BRST_CNT_WIDTH'(INTPOL_W_WORD_MAX);
                    memreq_we_o   = 1'b1;
                    memreq_addr_o = SDDATA_ADDR_OFFSET + 24'(intpol_w_brst_offset_q) + 24'(burst_send_cnt_q);
                    memreq_din_o  = {32'b0, intpol_w_dout_i[63:32], 32'b0, intpol_w_dout_i[31:0]};
                    memreq_sel_o  = 16'h0F0F;

                    if (memreq_send_a) begin
                        intpol_w_rd_en_o = 1'b1;

                        burst_send_cnt_d = burst_send_cnt_q + BRST_CNT_WIDTH'(1);
                    end

                    if (memreq_ack_i) begin
                        burst_recv_cnt_d = burst_recv_cnt_q + BRST_CNT_WIDTH'(1);
                        if (burst_recv_cnt_q == BRST_CNT_WIDTH'(INTPOL_W_WORD_MAX - 1)) begin
                            intpol_w_brst_offset_d = intpol_w_brst_offset_q + 15'(INTPOL_W_WORD_MAX);
                            busy_d = '0;
                        end
                    end
                end

                SEEDID_R: begin
                    memreq_en_o   = !first_frame_q && (burst_send_cnt_q < BRST_CNT_WIDTH'(SEEDID_R_WORD_MAX)) && seedid_r_send_in_frame;
                    memreq_we_o   = '0;
                    memreq_addr_o = (active_mem_q ? SDID_A_ADDR_OFFSET : SDID_B_ADDR_OFFSET) + 24'({seedid_r_send_y, 7'b0} + {seedid_r_send_y, 5'b0}) + 24'(seedid_r_send_x); // * 160 as shifts (DSP too slow)

                    if (memreq_send_a || seedid_r_padding_a || seedid_r_init_a) begin
                        burst_send_cnt_d = burst_send_cnt_q + BRST_CNT_WIDTH'(1);
                        if (seedid_r_word_cnt_q == 4'(8)) begin
                            seedid_r_word_cnt_d = '0;
                            seedid_r_row_cnt_d  = seedid_r_row_cnt_q + 7'(1);
                        end else begin
                            seedid_r_word_cnt_d = seedid_r_word_cnt_q + 4'(1);
                        end
                    end

                    if (memreq_ack_i || seedid_r_padding_a || seedid_r_init_a) begin
                        seedid_r_align_wr_en_o  = 1'b1;

                        burst_recv_cnt_d = burst_recv_cnt_q + BRST_CNT_WIDTH'(1);
                        if (burst_recv_cnt_q == BRST_CNT_WIDTH'(SEEDID_R_WORD_MAX - 1)) begin
                            seedid_r_word_cnt_d = '0;
                            seedid_r_row_cnt_d  = -7'sd7;

                            if (seedid_r_tile_x_q == 12'sd1243) begin
                                seedid_r_tile_x_d   = -12'sd7;
                                seedid_r_tile_y_d   = seedid_r_tile_y_q + 10'd50;
                            end else begin
                                seedid_r_tile_x_d   = seedid_r_tile_x_q + 12'sd50;
                            end

                            busy_d = '0;
                        end
                    end
                end

                SDDATA_R: begin
                    memreq_en_o   = burst_send_cnt_q < BRST_CNT_WIDTH'(SDDATA_R_WORD_MAX) && !sddata_r_req_empty_i;
                    memreq_we_o   = '0;
                    memreq_addr_o = SDDATA_ADDR_OFFSET + 24'(sddata_r_req_dout_i[15:1]);
                    memreq_aux_o  = sddata_r_req_dout_i;

                    if (memreq_send_a) begin
                        burst_send_cnt_d = burst_send_cnt_q + BRST_CNT_WIDTH'(1);
                        sddata_r_req_rd_en_o = 1'b1;
                    end

                    if (memreq_ack_i) begin
                        burst_recv_cnt_d = burst_recv_cnt_q + BRST_CNT_WIDTH'(1);
                        sddata_r_data_wr_en_o = 1'b1;
                    end

                    if ((burst_recv_cnt_q == burst_send_cnt_q) && (burst_recv_cnt_q == BRST_CNT_WIDTH'(SDDATA_R_WORD_MAX - 1) || sddata_r_req_empty_i)) begin
                        busy_d = '0;
                    end
                end

                SEEDID_W: begin
                    memreq_en_o   = (burst_send_cnt_q < BRST_CNT_WIDTH'(SEEDID_W_WORD_MAX)) && seedid_w_send_in_frame;
                    memreq_we_o   = 1'b1;
                    memreq_addr_o = (active_mem_q ? SDID_B_ADDR_OFFSET : SDID_A_ADDR_OFFSET) + 24'({seedid_w_send_y, 7'b0} + {seedid_w_send_y, 5'b0}) + 24'(seedid_w_send_x); // * 160 as shifts (DSP too slow)
                    memreq_din_o  = seedid_w_dout_i;
                    if (seedid_w_word_cnt_q == '0) begin
                        case (seedid_w_tile_x_q[2:1])
                            2'b00: memreq_sel_o  = 16'hFFFF;
                            2'b01: memreq_sel_o  = 16'hFFF0;
                            2'b10: memreq_sel_o  = 16'hFF00;
                            2'b11: memreq_sel_o  = 16'hF000;
                        endcase
                    end else if (seedid_w_word_cnt_q == 3'd6) begin
                        case (seedid_w_tile_x_q[2:1])
                            2'b00: memreq_sel_o  = 16'h000F;
                            2'b01: memreq_sel_o  = 16'h00FF;
                            2'b10: memreq_sel_o  = 16'h0FFF;
                            2'b11: memreq_sel_o  = 16'hFFFF;
                        endcase
                    end else begin
                        memreq_sel_o  = 16'hFFFF;
                    end

                    if (memreq_send_a || seedid_w_padding_a) begin
                        seedid_w_rd_en_o  = 1'b1;

                        burst_send_cnt_d = burst_send_cnt_q + BRST_CNT_WIDTH'(1);
                        if (seedid_w_word_cnt_q == 3'(6)) begin
                            seedid_w_word_cnt_d = '0;
                            seedid_w_row_cnt_d  = seedid_w_row_cnt_q + 6'(1);
                        end else begin
                            seedid_w_word_cnt_d = seedid_w_word_cnt_q + 3'(1);
                        end
                    end

                    if (memreq_ack_i || seedid_w_padding_a) begin
                        burst_recv_cnt_d = burst_recv_cnt_q + BRST_CNT_WIDTH'(1);
                        if (burst_recv_cnt_q == BRST_CNT_WIDTH'(SEEDID_W_WORD_MAX - 1)) begin
                            seedid_w_word_cnt_d = '0;
                            seedid_w_row_cnt_d  = '0;

                            if (seedid_w_tile_x_q == 11'd1250) begin
                                seedid_w_tile_x_d   = '0;
                                seedid_w_tile_y_d   = seedid_w_tile_y_q + 10'd50;
                            end else begin
                                seedid_w_tile_x_d   = seedid_w_tile_x_q + 11'd50;
                            end

                            busy_d = '0;
                        end
                    end
                end

                PIXRGB_W: begin
                    memreq_en_o   = (burst_send_cnt_q < BRST_CNT_WIDTH'(PIXRGB_W_WORD_MAX)) && pixrgb_w_send_in_frame;
                    memreq_we_o   = 1'b1;
                    memreq_addr_o = (active_mem_q ? PRGB_B_ADDR_OFFSET : PRGB_A_ADDR_OFFSET) + 24'(pixrgb_w_send_y * 9'd256) + 24'(pixrgb_w_send_x);
                    memreq_din_o  = pixrgb_w_dout_i;
                    memreq_sel_o  = 16'hFFFF;

                    if (memreq_send_a || pixrgb_w_padding_a) begin
                        pixrgb_w_rd_en_o  = 1'b1;

                        burst_send_cnt_d = burst_send_cnt_q + BRST_CNT_WIDTH'(1);
                        if (pixrgb_w_word_cnt_q == 4'(9)) begin
                            pixrgb_w_word_cnt_d = '0;
                            pixrgb_w_row_cnt_d  = pixrgb_w_row_cnt_q + 6'(1);
                        end else begin
                            pixrgb_w_word_cnt_d = pixrgb_w_word_cnt_q + 4'(1);
                        end
                    end

                    if (memreq_ack_i || pixrgb_w_padding_a) begin
                        burst_recv_cnt_d = burst_recv_cnt_q + BRST_CNT_WIDTH'(1);
                        if (burst_recv_cnt_q == BRST_CNT_WIDTH'(PIXRGB_W_WORD_MAX - 1)) begin
                            pixrgb_w_word_cnt_d = '0;
                            pixrgb_w_row_cnt_d  = '0;

                            if (pixrgb_w_tile_x_q == 8'd250) begin
                                pixrgb_w_tile_x_d   = '0;
                                pixrgb_w_tile_y_d   = pixrgb_w_tile_y_q + 10'd50;
                            end else begin
                                pixrgb_w_tile_x_d   = pixrgb_w_tile_x_q + 8'd10;
                            end

                            busy_d = '0;
                        end
                    end
                end

                PIXRGB_R: begin
                    memreq_en_o   = burst_send_cnt_q < BRST_CNT_WIDTH'(PIXRGB_R_WORD_MAX);
                    memreq_we_o   = '0;
                    memreq_addr_o = (active_mem_q ? PRGB_A_ADDR_OFFSET : PRGB_B_ADDR_OFFSET) + 24'(pixrgb_r_brst_cnt_q * 9'(PIXRGB_R_WORD_MAX)) + 24'(burst_send_cnt_q);

                    if (memreq_send_a) begin
                        burst_send_cnt_d = burst_send_cnt_q + BRST_CNT_WIDTH'(1);
                    end

                    if (memreq_ack_i) begin
                        pixrgb_r_wr_en_o = 1'b1;

                        burst_recv_cnt_d = burst_recv_cnt_q + BRST_CNT_WIDTH'(1);
                        if (burst_recv_cnt_q == BRST_CNT_WIDTH'(PIXRGB_R_WORD_MAX - 1)) begin
                            pixrgb_r_brst_cnt_d = pixrgb_r_brst_cnt_q + 10'(1);
                            busy_d = '0;
                        end
                    end
                end
                default: ;
            endcase

        end else begin
            if (pixrgb_r_brst_cnt_q == 10'd720) begin
                pixrgb_r_brst_cnt_d = '0;
            end

            burst_recv_cnt_d    = '0;
            burst_send_cnt_d    = '0;

            // priority state transitions only on request
            if (req_pixrgb_r) begin
                mem_state_d = PIXRGB_R;
                busy_d  = 1'b1;
            end else if (req_intpol_w) begin
                mem_state_d = INTPOL_W;
                busy_d  = 1'b1;
            end else if (req_destid_r) begin
                mem_state_d = DESTID_R;
                busy_d  = 1'b1;
            end else if (req_sddata_r) begin
                mem_state_d = SDDATA_R;
                busy_d  = 1'b1;
            end else if (req_seedid_w) begin
                mem_state_d = SEEDID_W;
                busy_d  = 1'b1;
            end else if (req_pixrgb_w) begin
                mem_state_d = PIXRGB_W;
                busy_d  = 1'b1;
            end else if (req_seedid_r) begin
                mem_state_d = SEEDID_R;
                busy_d  = 1'b1;

                new_tile_v_o = 1'b1;
            end
        end

        case (frame_state_q)
            FRAME_IDLE: begin
                if (animation_start_q && !fifo_rst_busy_i) begin
                    animation_start_d = '0;
                    animation_restart_o = 1'b1;
                    first_frame_d = 1'b1;

                    frame_state_d = FRAME_INTPOL;
                end
            end

            FRAME_INTPOL: begin
                if ((destid_r_brst_offset_q == 13'd7200) && (intpol_w_brst_offset_q == 15'd28800)) begin
                    destid_r_brst_offset_d = '0;
                    intpol_w_brst_offset_d = '0;

                    frame_state_d = FRAME_JFA;
                end
            end

            FRAME_JFA: begin
                if ((seedid_r_tile_y_q == 10'd750) && (seedid_w_tile_y_q == 10'd750) && (pixrgb_w_tile_y_q == 10'd750)) begin
                    seedid_r_word_cnt_d     = '0;
                    seedid_r_tile_x_d       = -12'sd7;
                    seedid_r_row_cnt_d      = -7'sd7;
                    seedid_r_tile_y_d       = '0;

                    seedid_w_word_cnt_d     = '0;
                    seedid_w_tile_x_d       = '0;
                    seedid_w_row_cnt_d      = '0;
                    seedid_w_tile_y_d       = '0;

                    pixrgb_w_word_cnt_d     = '0;
                    pixrgb_w_tile_x_d       = '0;
                    pixrgb_w_row_cnt_d      = '0;
                    pixrgb_w_tile_y_d       = '0;

                    frame_state_d = FRAME_READY;
                end
            end

            FRAME_READY: begin
                if (!busy_q && (pixrgb_r_brst_cnt_q == 10'd720 || first_animation_q)) begin
                    if (animation_start_q && !fifo_rst_busy_i) begin
                        animation_start_d = '0;
                        animation_restart_o = 1'b1;
                        first_frame_d = 1'b1;

                        frame_state_d = FRAME_INTPOL;
                    end else if (first_frame_q || !animation_display_input_i) begin
                        first_animation_d = '0;
                        first_frame_d = '0;
                        animation_new_frame_o = 1'b1;
                        active_mem_d = ~active_mem_q;

                        frame_state_d = FRAME_INTPOL;
                    end
                end
            end
        endcase
    end

    assign error_o = '0;

endmodule

`default_nettype wire
