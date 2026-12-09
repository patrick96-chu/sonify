`timescale 1ns / 1ps
`default_nettype none

module hdmi_out #(
    parameter int ACTIVE_H_PIXELS = 1280,
    parameter int H_FRONT_PORCH = 110,
    parameter int H_SYNC_WIDTH = 40,
    parameter int H_BACK_PORCH = 220,
    parameter int ACTIVE_LINES = 720,
    parameter int V_FRONT_PORCH = 5,
    parameter int V_SYNC_WIDTH = 5,
    parameter int V_BACK_PORCH = 20
)(
    input  wire          clk_pixel,
    input  wire          rst,

    input  wire  [127:0] d_out,
    input  wire          empty,
    output logic         rd_en,

    output logic [9:0]   tmds_10b [0:2],

    output logic         new_frame,
    output logic         underflow
);
    localparam int WORDS_PER_FRAME = ACTIVE_H_PIXELS * ACTIVE_LINES / 5;

    // 1. video sig gen (lab 7 top level):
    logic h_sync_hdmi;
    logic v_sync_hdmi;
    logic [10:0] h_count_hdmi;
    logic [9:0] v_count_hdmi;
    logic active_draw_hdmi;
    logic new_frame_hdmi;
    logic [5:0] frame_count_hdmi;
    video_sig_gen #(
        .ACTIVE_H_PIXELS(ACTIVE_H_PIXELS),
        .H_FRONT_PORCH(H_FRONT_PORCH),
        .H_SYNC_WIDTH(H_SYNC_WIDTH),
        .H_BACK_PORCH(H_BACK_PORCH),
        .ACTIVE_LINES(ACTIVE_LINES),
        .V_FRONT_PORCH(V_FRONT_PORCH),
        .V_SYNC_WIDTH(V_SYNC_WIDTH),
        .V_BACK_PORCH(V_BACK_PORCH)
    ) vsg (
        .pixel_clk(clk_pixel),
        .rst(rst),
        .h_count(h_count_hdmi),
        .v_count(v_count_hdmi),
        .v_sync(v_sync_hdmi),
        .h_sync(h_sync_hdmi),
        .new_frame(new_frame_hdmi),
        .active_draw(active_draw_hdmi),
        .frame_count(frame_count_hdmi));
    assign new_frame = new_frame_hdmi;

    // 2. fifo (axi stream, 128-bit chunks, similar to lab 7 high def frame buffer):
    logic [127:0] display_axis_tdata;
    logic display_axis_tlast;
    logic display_axis_tready;
    logic display_axis_tvalid;
    assign display_axis_tvalid = !empty;
    assign display_axis_tdata = d_out;
    assign rd_en = display_axis_tvalid && display_axis_tready;
    logic [$clog2(WORDS_PER_FRAME) - 1:0] chunk_count;
    evt_counter #(.MAX_COUNT(WORDS_PER_FRAME - 1), .WIDTH($clog2(WORDS_PER_FRAME))) chunk_counter (
        .clk(clk_pixel),
        .rst(rst),
        .evt(rd_en),
        .count(chunk_count));
    assign display_axis_tlast = (chunk_count == WORDS_PER_FRAME - 1);

    // 3. unstacker (lab 7 frame buffer as well), 5 x 24 instead of 8 x 16):
    logic frame_buff_tvalid;
    logic frame_buff_tready;
    logic [23:0] frame_buff_tdata;
    logic frame_buff_tlast;
    unstacker #(
        .PIXEL_WIDTH(24),
        .PIXELS_PER_CHUNK(5)
    ) unstacker_inst(
        .clk(clk_pixel),
        .rst(rst),
        .chunk_tvalid(display_axis_tvalid),
        .chunk_tready(display_axis_tready),
        .chunk_tdata(display_axis_tdata),
        .chunk_tlast(display_axis_tlast),
        .pixel_tvalid(frame_buff_tvalid),
        .pixel_tready(frame_buff_tready),
        .pixel_tdata(frame_buff_tdata),
        .pixel_tlast(frame_buff_tlast)
    );

    // 4. frame_buff_tready - hold frame last pixel until end of screen:
    always_comb begin
        if (frame_buff_tvalid && frame_buff_tlast) begin
            frame_buff_tready = h_count_hdmi == ACTIVE_H_PIXELS - 1 && v_count_hdmi == ACTIVE_LINES - 1;
        end else begin
            frame_buff_tready = h_count_hdmi < ACTIVE_H_PIXELS && v_count_hdmi < ACTIVE_LINES;
        end
    end
    logic [23:0] frame_buff_dram;
    assign frame_buff_dram = frame_buff_tvalid ? frame_buff_tdata : 24'h204CB8;

    // underflow logic:
    logic aligned;
    always_ff @(posedge clk_pixel) begin
        aligned <= rst ? 0 : (aligned || (frame_buff_tvalid && frame_buff_tready && frame_buff_tlast));
        underflow <= rst ? 0 : (underflow || (aligned && active_draw_hdmi && !frame_buff_tvalid));
    end

    // 5. hdmi output
    logic [7:0] red, green, blue;
    assign {red, green, blue} = frame_buff_dram;
    tmds_encoder tmds_red(
        .clk(clk_pixel),
        .rst(rst),
        .video_data(red),
        .control(2'b0),
        .video_enable(active_draw_hdmi),
        .tmds(tmds_10b[2])
    );
    tmds_encoder tmds_green(
        .clk(clk_pixel),
        .rst(rst),
        .video_data(green),
        .control(2'b0),
        .video_enable(active_draw_hdmi),
        .tmds(tmds_10b[1])
    );
    tmds_encoder tmds_blue(
        .clk(clk_pixel),
        .rst(rst),
        .video_data(blue),
        .control({v_sync_hdmi,h_sync_hdmi}),
        .video_enable(active_draw_hdmi),
        .tmds(tmds_10b[0])
    );
endmodule

`default_nettype wire
