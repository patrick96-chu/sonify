`include "definitions.sv"

`timescale 1ns / 1ps
`default_nettype none

// sonify top level
// load the target image (sw[1] = 1), then the source image (sw[1] = 0) over UART.
// sonify starts when the source image finishes, and the animation starts when sonify is done.
// Controls:
//   btn[0]  : reset
//   btn[1]  : start animation
//   btn[2]  : start sonify
//   btn[3]  : camera capture
//   sw[0]   : hold current frame
//   sw[1]   : UART uploads to the target (1) or the source (0)
//   sw[2]   : nonlinear (eased) animation (1) or linear (0)
//   sw[3]   : sonify cycle count low 32 bits (0) or hi 32 bits (1)
//   sw[15:8]: sonify iterations = sw[15:8] * 65536
// LEDs debugging:
//   led[0]  : hdmi underflow
//   led[1]  : animation_top error
//   led[2]  : animation_top fifo overflow
//   led[3]  : animation_top fifo underflow
//   led[4]  : jfa seed table overflow
//   led[5]  : source image loaded
//   led[6]  : target image loaded
//   led[7]  : sonify running
//   led[8]  : sonify done
//   led[9]  : camera configured
//   led[10] : camera capturing a frame
//   led[11] : image load fifo overflow
//   led[13] : first anim frame done, hdmi reading from dram
//   led[14] : ddr3 calibration done
//   led[15] : clocks locked
module top_level
    import definitions::*;
(
        input wire          clk_100mhz,
        output logic [15:0] led,
        input wire [15:0]   sw,
        input wire [3:0]    btn,
        output logic [2:0]  rgb0,
        output logic [2:0]  rgb1,
        // seven segment
        output logic [3:0]  ss0_an,//anode control for upper four digits of seven-seg display
        output logic [3:0]  ss1_an,//anode control for lower four digits of seven-seg display
        output logic [6:0]  ss0_c,//cathode controls for the segments of upper four digits
        output logic [6:0]  ss1_c,//cathode controls for the segments of lower four digits
        // uart (laptop)
        input wire          uart_rxd,
        output logic        uart_txd,
        // camera
        input wire [7:0]    camera_d, // 8 parallel data wires
        output logic        cam_xclk, // XC driving camera
        input wire          cam_h_sync, // camera h_sync wire
        input wire          cam_v_sync, // camera v_sync wire
        input wire          cam_pclk, // camera pixel clock
        inout wire          i2c_scl, // i2c inout clock
        inout wire          i2c_sda, // i2c inout data
        // hdmi
        output logic [2:0]  hdmi_tx_p, //hdmi output signals (positives) (blue, green, red)
        output logic [2:0]  hdmi_tx_n, //hdmi output signals (negatives) (blue, green, red)
        output logic        hdmi_clk_p, hdmi_clk_n, //differential hdmi clock
        // SDRAM (DDR3) ports
        inout wire [15:0]   ddr3_dq, //data input/output
        inout wire [1:0]    ddr3_dqs_n, //data input/output differential strobe (negative)
        inout wire [1:0]    ddr3_dqs_p, //data input/output differential strobe (positive)
        output wire [13:0]  ddr3_addr, //address
        output wire [2:0]   ddr3_ba, //bank address
        output wire         ddr3_ras_n, //row active strobe
        output wire         ddr3_cas_n, //column active strobe
        output wire         ddr3_we_n, //write enable
        output wire         ddr3_reset_n, //reset (active low!!!)
        output wire         ddr3_clk_p, //general differential clock (p)
        output wire         ddr3_clk_n, //general differential clock (n)
        output wire         ddr3_clke, //clock enable
        output wire [1:0]   ddr3_dm, //data mask
        output wire         ddr3_odt //on-die termination (helps impedance match)
);

    // shut up those RGBs and the seven segment (anodes/cathodes active low)
    assign rgb0 = 0;
    assign rgb1 = 0;


    // clocks (from lab07 top_level.sv):
    // clk_controller 83.33 : ddr3 user side, dram_arbiter, animation_top m_clk
    // clk_ddr3(_90) 333.33 : ddr3 phy
    // clk_camera 200 : camera, uart, ddr3 i_ref_clk
    // clk_jfa 166.67 : animation_top s_clk
    // clk_pixel 74.25 : hdmi (animation_top h_clk, hdmi_out), clk_5x for serializers
    logic clk_controller;
    logic clk_ddr3;
    logic clk_ddr3_90;
    logic clk_camera;
    logic clk_xc;
    logic clk_100_passthrough;
    logic clk_jfa;
    logic lab06_clk_locked;
    lab06_clk_wiz lcw(
        .reset(btn[0]),
        .clk_in1(clk_100mhz),
        .clk_camera(clk_camera),
        .clk_xc(clk_xc),
        .clk_passthrough(clk_100_passthrough),
        .clk_jfa(clk_jfa),
        .clk_controller(clk_controller),
        .clk_ddr3(clk_ddr3),
        .clk_ddr3_90(clk_ddr3_90),
        .locked(lab06_clk_locked)
    );
    logic clk_pixel;
    logic clk_5x;
    logic clk_pixel_locked;
    cw_hdmi_clk_wiz wizard_hdmi(
        .sysclk(clk_100_passthrough),
        .clk_pixel(clk_pixel),
        .clk_tmds(clk_5x),
        .reset(1'b0),
        .locked(clk_pixel_locked)
    );

    // resets, synced
    logic sys_rst;
    assign sys_rst = btn[0] || !lab06_clk_locked || !clk_pixel_locked;

    logic [1:0] sys_rst_camera_buf = 2'b11;
    logic [1:0] sys_rst_controller_buf = 2'b11;
    logic [1:0] sys_rst_pixel_buf = 2'b11;
    logic [1:0] sys_rst_jfa_buf = 2'b11;
    always_ff @(posedge clk_camera) begin
        sys_rst_camera_buf <= {sys_rst, sys_rst_camera_buf[1]};
    end
    always_ff @(posedge clk_controller) begin
        sys_rst_controller_buf <= {sys_rst, sys_rst_controller_buf[1]};
    end
    always_ff @(posedge clk_pixel) begin
        sys_rst_pixel_buf <= {sys_rst, sys_rst_pixel_buf[1]};
    end
    always_ff @(posedge clk_jfa) begin
        sys_rst_jfa_buf <= {sys_rst, sys_rst_jfa_buf[1]};
    end

    logic sys_rst_camera;
    logic sys_rst_controller;
    logic sys_rst_pixel;
    logic sys_rst_jfa;
    assign sys_rst_camera = sys_rst_camera_buf[0];
    assign sys_rst_controller = sys_rst_controller_buf[0];
    assign sys_rst_pixel = sys_rst_pixel_buf[0];
    assign sys_rst_jfa = sys_rst_jfa_buf[0];

    // controls, synced
    logic [2:0] btn1_buf;
    logic [2:0] btn2_buf;
    logic [1:0] sw0_buf;
    logic [1:0] sw2_buf;
    logic [1:0] sw3_buf;
    logic [7:0] sw_iter_buf [1:0];
    always_ff @(posedge clk_controller) begin
        btn1_buf <= {btn1_buf[1:0], btn[1]};
        btn2_buf <= {btn2_buf[1:0], btn[2]};
        sw0_buf <= {sw0_buf[0], sw[0]};
        sw2_buf <= {sw2_buf[0], sw[2]};
        sw3_buf <= {sw3_buf[0], sw[3]};
        sw_iter_buf[0] <= sw[15:8];
        sw_iter_buf[1] <= sw_iter_buf[0];
    end

    logic animation_start;
    logic animation_display_input;
    logic sonify_done;
    logic ddr3_calib_complete;
    // started by the button or by sonify finishing
    assign animation_start = ((btn1_buf[1] && !btn1_buf[2]) || sonify_done) && ddr3_calib_complete;
    assign animation_display_input = sw0_buf[1];

    // dram
    // client 0: image loader
    // client 1: animation_top
    // client 2: sonify
    localparam int CLIENTS = 3;
    logic [CLIENTS - 1:0] memreq_en;
    logic [CLIENTS - 1:0] memreq_we;
    logic [23:0]          memreq_addr [CLIENTS - 1:0];
    logic [15:0]          memreq_aux_req [CLIENTS - 1:0];
    logic [127:0]         memreq_din [CLIENTS - 1:0];
    logic [15:0]          memreq_sel [CLIENTS - 1:0];
    logic [CLIENTS - 1:0] memreq_busy;
    logic [CLIENTS - 1:0] memreq_ack;
    logic [127:0]         memreq_dout;
    logic [15:0]          memreq_aux_resp;

    assign memreq_aux_req[0] = '0;
    assign memreq_aux_req[2] = '0;

    logic         wb_stb;
    logic         wb_we;
    logic [23:0]  wb_addr;
    logic [15:0]  wb_aux_req;
    logic [127:0] wb_wdata;
    logic [15:0]  wb_sel;
    logic         wb_stall;
    logic         wb_ack;
    logic [15:0]  wb_aux_resp;
    logic [127:0] wb_rdata;

    dram_arbiter #(
        .N(CLIENTS),
        .ADDR_W(24)
    ) arbiter (
        .clk(clk_controller),
        .rst(sys_rst_controller),
        .memreq_en_i(memreq_en),
        .memreq_we_i(memreq_we),
        .memreq_addr_i(memreq_addr),
        .memreq_aux_i(memreq_aux_req),
        .memreq_din_i(memreq_din),
        .memreq_sel_i(memreq_sel),
        .memreq_busy_o(memreq_busy),
        .memreq_ack_o(memreq_ack),
        .memreq_aux_o(memreq_aux_resp),
        .memreq_dout_o(memreq_dout),
        .wb_cyc(), // UberDDR3's i_wb_cyc is tied to 1, like lab07
        .wb_stb(wb_stb),
        .wb_we(wb_we),
        .wb_addr(wb_addr),
        .wb_aux_o(wb_aux_req),
        .wb_wdata(wb_wdata),
        .wb_sel(wb_sel),
        .wb_stall(wb_stall),
        .wb_ack(wb_ack),
        .wb_aux_i(wb_aux_resp),
        .wb_rdata(wb_rdata)
    );

    ddr3_top #(
        .CONTROLLER_CLK_PERIOD(12_000), //ps, clock period of the controller interface
        .DDR3_CLK_PERIOD(3_000), //ps, clock period of the DDR3 RAM device (must be 1/4 of the CONTROLLER_CLK_PERIOD)
        .ROW_BITS(14), //width of row address
        .COL_BITS(10), //width of column address
        .BA_BITS(3), //width of bank address
        .BYTE_LANES(2), //number of DDR3 modules to be controlled
        .AUX_WIDTH(16), //width of aux line (must be >= 4)
        .WB2_ADDR_BITS(32), //width of 2nd wishbone address bus
        .WB2_DATA_BITS(32), //width of 2nd wishbone data bus
        .MICRON_SIM(0), //enable faster simulation for micron ddr3 model (shorten POWER_ON_RESET_HIGH and INITIAL_CKE_LOW)
        .ODELAY_SUPPORTED(0), //set to 1 when ODELAYE2 is supported
        .SECOND_WISHBONE(0), //set to 1 if 2nd wishbone is needed
        .ECC_ENABLE(0), // set to 1 or 2 to add ECC (1 = Side-band ECC per burst, 2 = Side-band ECC per 8 bursts , 3 = Inline ECC )
        .WB_ERROR(0) // set to 1 to support Wishbone error (asserts at ECC double bit error)
    ) ddr3_top (
        //clock and reset
        .i_controller_clk(clk_controller),
        .i_ddr3_clk(clk_ddr3), //i_controller_clk has period of CONTROLLER_CLK_PERIOD, i_ddr3_clk has period of DDR3_CLK_PERIOD
        .i_ref_clk(clk_camera),
        .i_ddr3_clk_90(clk_ddr3_90),
        .i_rst_n(!sys_rst_controller && lab06_clk_locked),

        // Inputs
        .i_wb_cyc(1'b1), //bus cycle active (1 = normal operation, 0 = all ongoing transaction are to be cancelled)
        .i_wb_stb(wb_stb), //request a transfer
        .i_wb_we(wb_we), //write-enable (1 = write, 0 = read)
        .i_wb_addr(wb_addr), //burst-addressable {row,bank,col}
        .i_wb_data(wb_wdata), //write data, for a 4:1 controller data width is 8 times the number of pins on the device
        .i_wb_sel(wb_sel), //byte strobe for write (1 = write the byte)
        .i_aux(wb_aux_req), //for AXI-interface compatibility (given upon strobe)

        // Outputs
        .o_wb_stall(wb_stall), //1 = busy, cannot accept requests
        .o_wb_ack(wb_ack), //1 = read/write request has completed
        .o_wb_err(), //1 = Error due to ECC double bit error (fixed to 0 if WB_ERROR = 0)
        .o_wb_data(wb_rdata), //read data, for a 4:1 controller data width is 8 times the number of pins on the device
        .o_aux(wb_aux_resp),

        // DDR3 I/O Interface
        .o_ddr3_clk_p(ddr3_clk_p),
        .o_ddr3_clk_n(ddr3_clk_n),
        .o_ddr3_reset_n(ddr3_reset_n),
        .o_ddr3_cke(ddr3_clke), // CKE
        .o_ddr3_cs_n(), // chip select signal (controls rank 1 only) tied to 0 on this board by default.
        .o_ddr3_ras_n(ddr3_ras_n), // RAS#
        .o_ddr3_cas_n(ddr3_cas_n), // CAS#
        .o_ddr3_we_n(ddr3_we_n), // WE#
        .o_ddr3_addr(ddr3_addr),
        .o_ddr3_ba_addr(ddr3_ba),
        .io_ddr3_dq(ddr3_dq),
        .io_ddr3_dqs(ddr3_dqs_p),
        .io_ddr3_dqs_n(ddr3_dqs_n),
        .o_ddr3_dm(ddr3_dm),
        .o_ddr3_odt(ddr3_odt), // on-die termination
        .o_calib_complete(ddr3_calib_complete),
        .o_debug1(),
        .i_user_self_refresh(1'b0)
    );

    // image loader (uart receiver):
    localparam int NUM_PIXELS = 320 * 180;
    logic [1:0] uart_rxd_buf = 2'b11;
    logic [1:0] sw1_buf;
    always_ff @(posedge clk_camera) begin
        uart_rxd_buf <= {uart_rxd_buf[0], uart_rxd};
        sw1_buf <= {sw1_buf[0], sw[1]};
    end

    logic [39:0] uart_d_in;
    logic        uart_wr_en;
    logic        load_full;
    logic        load_wr_rst_busy;

    uart_image_input uart_in (
        .clk(clk_camera),
        .rst(sys_rst_camera),
        .uart_din(uart_rxd_buf[1]),
        .uart_dout(uart_txd),
        .d_in(uart_d_in),
        .wr_en(uart_wr_en),
        .full(load_full || load_wr_rst_busy),
        .image_done()
    );

    // camera:
    assign cam_xclk = clk_xc;
    logic [7:0] camera_d_buf [1:0];
    logic [1:0] cam_h_sync_buf;
    logic [1:0] cam_v_sync_buf;
    logic [1:0] cam_pclk_buf;
    logic [2:0] btn3_buf;
    always_ff @(posedge clk_camera) begin
        camera_d_buf[1] <= camera_d;
        camera_d_buf[0] <= camera_d_buf[1];
        cam_h_sync_buf <= {cam_h_sync, cam_h_sync_buf[1]};
        cam_v_sync_buf <= {cam_v_sync, cam_v_sync_buf[1]};
        cam_pclk_buf <= {cam_pclk, cam_pclk_buf[1]};
        btn3_buf <= {btn3_buf[1:0], btn[3]};
    end

    logic [10:0] camera_h_count;
    logic [9:0] camera_v_count;
    logic [15:0] camera_pixel;
    logic camera_valid;

    pixel_reconstruct reconstruct (
        .clk(clk_camera),
        .rst(sys_rst_camera),
        .camera_pclk(cam_pclk_buf[0]),
        .camera_h_sync(cam_h_sync_buf[0]),
        .camera_v_sync(cam_v_sync_buf[0]),
        .camera_data(camera_d_buf[0]),
        .pixel_valid(camera_valid),
        .pixel_h_count(camera_h_count),
        .pixel_v_count(camera_v_count),
        .pixel_data(camera_pixel)
    );

    // rgb565 -> rgb888
    logic [7:0] camera_rgb [3];
    assign camera_rgb[2] = {camera_pixel[15:11], camera_pixel[15:13]};
    assign camera_rgb[1] = {camera_pixel[10:5], camera_pixel[10:9]};
    assign camera_rgb[0] = {camera_pixel[4:0], camera_pixel[4:2]};

    logic [10:0] reduced_h_count;
    logic [9:0] reduced_v_count;
    logic [7:0] reduced_rgb [3];
    logic reduced_valid;

    resolution_reducer reducer (
        .clk(clk_camera),
        .rst(sys_rst_camera),
        .h_count_i(camera_h_count),
        .v_count_i(camera_v_count),
        .data_i(camera_rgb),
        .data_v_i(camera_valid),
        .h_count_o(reduced_h_count),
        .v_count_o(reduced_v_count),
        .data_o(reduced_rgb),
        .data_v_o(reduced_valid)
    );

    logic [39:0] camera_d_in;
    logic camera_wr_en;
    logic camera_capturing;

    frame_capture capture (
        .clk(clk_camera),
        .rst(sys_rst_camera),
        .capture(btn3_buf[1] && !btn3_buf[2]),
        .h_count(reduced_h_count),
        .v_count(reduced_v_count),
        .data(reduced_rgb),
        .data_v(reduced_valid),
        .d_in(camera_d_in),
        .wr_en(camera_wr_en),
        .busy(camera_capturing),
        .done()
    );

    // camera config, 1 s after reset (similar to lab 6)
    logic [$clog2(200_000_000):0] config_count;
    logic cr_init_valid, cr_init_ready, camera_configured;
    always_ff @(posedge clk_camera) begin
        if (sys_rst_camera) begin
            config_count <= 0;
            cr_init_valid <= 0;
            camera_configured <= 0;
        end else if (config_count < 200_000_000) begin
            config_count <= config_count + 1;
            cr_init_valid <= (config_count == 200_000_000 - 1);
        end else if (cr_init_valid && cr_init_ready) begin
            cr_init_valid <= 0;
            camera_configured <= 1;
        end
    end

    logic [23:0] registers_dout;
    logic [7:0] registers_addr;

    xilinx_single_port_ram_read_first #(
        .RAM_WIDTH(24),
        .RAM_DEPTH(256),
        .RAM_PERFORMANCE("HIGH_PERFORMANCE"),
        .INIT_FILE("rom_vflip.mem")
    ) registers (
        .addra(registers_addr),
        .dina(24'b0),
        .clka(clk_camera),
        .wea(1'b0),
        .ena(1'b1),
        .rsta(sys_rst_camera),
        .regcea(1'b1),
        .douta(registers_dout)
    );

    logic con_scl_i, con_scl_o, con_scl_t;
    logic con_sda_i, con_sda_o, con_sda_t;
    IOBUF IOBUF_scl (.I(con_scl_o), .IO(i2c_scl), .O(con_scl_i), .T(con_scl_t));
    IOBUF IOBUF_sda (.I(con_sda_o), .IO(i2c_sda), .O(con_sda_i), .T(con_sda_t));

    camera_registers crw (
        .clk_in(clk_camera),
        .rst_in(sys_rst_camera),
        .init_valid(cr_init_valid),
        .init_ready(cr_init_ready),
        .scl_i(con_scl_i),
        .scl_o(con_scl_o),
        .scl_t(con_scl_t),
        .sda_i(con_sda_i),
        .sda_o(con_sda_o),
        .sda_t(con_sda_t),
        .bram_dout(registers_dout),
        .bram_addr(registers_addr)
    );

    // load fifo mux
    logic        load_wr_en;
    logic [40:0] load_din;
    logic        load_overflow;
    logic        load_overflowed;
    assign load_wr_en = uart_wr_en || camera_wr_en;
    assign load_din = {sw1_buf[1], camera_wr_en ? camera_d_in : uart_d_in};
    always_ff @(posedge clk_camera) begin
        load_overflowed <= sys_rst_camera ? 0 : (load_overflowed || load_overflow);
    end

    logic        load_rd_en;
    logic [40:0] load_dout;
    logic        load_empty;

    xpm_fifo_async_wrapper #(
        .WR_DEPTH(512),
        .WR_WIDTH(41),
        .RD_WIDTH(41)
    ) load_fifo (
        .wr_clk_i(clk_camera),
        .wr_rst_i(sys_rst_camera),
        .wr_rst_busy_o(load_wr_rst_busy),
        .rd_clk_i(clk_controller),
        .rd_rst_busy_o(),
        .wr_en_i(load_wr_en),
        .din_i(load_din),
        .rd_en_i(load_rd_en),
        .dout_o(load_dout),
        .full_o(load_full),
        .empty_o(load_empty),
        .prog_full_o(),
        .prog_empty_o(),
        .overflow_o(load_overflow),
        .underflow_o()
    );

    image_writer #(
        .SOURCE_ADDR(SDDATA_ADDR_OFFSET),
        .TARGET_ADDR(TARGET_ADDR_OFFSET)
    ) writer (
        .clk(clk_controller),
        .target(load_dout[40]),
        .d_out(load_dout[39:0]),
        .empty(load_empty),
        .rd_en(load_rd_en),
        .memreq_en_o(memreq_en[0]),
        .memreq_we_o(memreq_we[0]),
        .memreq_addr_o(memreq_addr[0]),
        .memreq_din_o(memreq_din[0]),
        .memreq_sel_o(memreq_sel[0]),
        .memreq_busy_i(memreq_busy[0])
    );

    // image is loaded once last pixel goes to the arbiter
    logic source_done;
    logic target_done;
    logic source_loaded;
    logic target_loaded;
    assign source_done = load_rd_en && !load_dout[40] && load_dout[39:24] == NUM_PIXELS - 1;
    assign target_done = load_rd_en && load_dout[40] && load_dout[39:24] == NUM_PIXELS - 1;
    always_ff @(posedge clk_controller) begin
        source_loaded <= sys_rst_controller ? 0 : (source_loaded || source_done);
        target_loaded <= sys_rst_controller ? 0 : (target_loaded || target_done);
    end

    // sonify on clk_controller: starts source image loads, or btn[2]
    logic start_sonify;
    logic sonify_ready;
    logic sonify_valid;
    logic sonify_finished;
    assign start_sonify = (source_done || (btn2_buf[1] && !btn2_buf[2])) && ddr3_calib_complete && sonify_ready;

    sonify #(
        .USE_HUNGARIAN(0)
    ) sonify_inst (
        .clk_i(clk_controller),
        .rst_i(sys_rst_controller),
        .valid_i(start_sonify),
        .ready_o(sonify_ready),
        .iterations_i({sw_iter_buf[1], 13'b0}),
        .target_addr_i(TARGET_ADDR_OFFSET),
        .ready_i(1'b1),
        .valid_o(sonify_valid),
        .iterations_done_o(),
        .swaps_o(),
        .memreq_en_o(memreq_en[2]),
        .memreq_we_o(memreq_we[2]),
        .memreq_addr_o(memreq_addr[2]),
        .memreq_din_o(memreq_din[2]),
        .memreq_sel_o(memreq_sel[2]),
        .memreq_busy_i(memreq_busy[2]),
        .memreq_ack_i(memreq_ack[2]),
        .memreq_dout_i(memreq_dout)
    );

    assign sonify_done = sonify_valid;
    always_ff @(posedge clk_controller) begin
        sonify_finished <= (sys_rst_controller || start_sonify) ? 0 : (sonify_finished || sonify_done);
    end

    // counting for benchmark
    logic sonify_timing;
    logic [31:0] sonify_cycles_low;
    logic [31:0] sonify_cycles_high;
    logic [6:0] timer_cat;

    always_ff @(posedge clk_controller) begin
        if (sys_rst_controller) sonify_timing <= 0;
        else if (start_sonify) sonify_timing <= 1;
        else if (sonify_done) sonify_timing <= 0;
    end

    evt_counter #(.MAX_COUNT(32'hffffffff), .WIDTH(32)) timer_low (
        .clk(clk_controller),
        .rst(sys_rst_controller || start_sonify),
        .evt(sonify_timing),
        .count(sonify_cycles_low)
    );

    evt_counter #(.MAX_COUNT(32'hffffffff), .WIDTH(32)) timer_high (
        .clk(clk_controller),
        .rst(sys_rst_controller || start_sonify),
        .evt(sonify_timing && (&sonify_cycles_low)),
        .count(sonify_cycles_high)
    );

    seven_segment_controller timer_display (
        .clk(clk_controller),
        .rst(sys_rst_controller),
        .val(sw3_buf[1] ? sonify_cycles_high : sonify_cycles_low),
        .cat(timer_cat),
        .an({ss0_an, ss1_an})
    );
    assign ss0_c = timer_cat;
    assign ss1_c = timer_cat;

    // animation
    // s_clk = clk_jfa (166.7 mhz), m_clk = clk_controller, h_clk = clk_pixel
    logic display_valid;
    logic pixrgb_r_rd_en;
    logic [127:0] pixrgb_r_dout;
    logic pixrgb_r_empty;
    logic jfa_seed_table_overflow;
    logic animation_fifo_overflow;
    logic animation_fifo_underflow;
    logic animation_error;

    animation_top animation (
        .s_clk_i(clk_jfa),
        .s_rst_i(sys_rst_jfa),

        .m_clk_i(clk_controller),
        .m_rst_i(sys_rst_controller),
        .animation_display_input_i(animation_display_input),
        .animation_start_i(animation_start),
        .animation_nonlinear_i(sw2_buf[1]),

        .memreq_en_o(memreq_en[1]),
        .memreq_we_o(memreq_we[1]),
        .memreq_addr_o(memreq_addr[1]),
        .memreq_aux_o(memreq_aux_req[1]),
        .memreq_din_o(memreq_din[1]),
        .memreq_sel_o(memreq_sel[1]),
        .memreq_busy_i(memreq_busy[1]),
        .memreq_ack_i(memreq_ack[1]),
        .memreq_aux_i(memreq_aux_resp),
        .memreq_dout_i(memreq_dout),

        .h_clk_i(clk_pixel),
        .h_rst_i(sys_rst_pixel),
        .h_display_valid_o(display_valid),

        .pixrgb_r_rd_en_i(pixrgb_r_rd_en),
        .pixrgb_r_dout_o(pixrgb_r_dout),
        .pixrgb_r_empty_o(pixrgb_r_empty),

        .s_jfa_seed_table_overflow_o(jfa_seed_table_overflow),
        .m_fifo_overflow_o(animation_fifo_overflow),
        .m_fifo_underflow_o(animation_fifo_underflow),
        .m_error_o(animation_error)
    );

    // hdmi_out
    logic [9:0] tmds_10b [0:2]; //output of each TMDS encoder!
    logic tmds_signal [2:0]; //output of each TMDS serializer!
    logic hdmi_underflow;

    hdmi_out hdmi (
        .clk_pixel(clk_pixel),
        .rst(sys_rst_pixel),
        .d_out(pixrgb_r_dout),
        .empty(pixrgb_r_empty),
        .rd_en(pixrgb_r_rd_en),
        .tmds_10b(tmds_10b),
        .new_frame(),
        .underflow(hdmi_underflow)
    );

    tmds_serializer red_ser(
        .clk_pixel(clk_pixel),
        .clk_5x(clk_5x),
        .rst(sys_rst_pixel),
        .tmds_in(tmds_10b[2]),
        .tmds_out(tmds_signal[2])
    );
    tmds_serializer green_ser(
        .clk_pixel(clk_pixel),
        .clk_5x(clk_5x),
        .rst(sys_rst_pixel),
        .tmds_in(tmds_10b[1]),
        .tmds_out(tmds_signal[1])
    );
    tmds_serializer blue_ser(
        .clk_pixel(clk_pixel),
        .clk_5x(clk_5x),
        .rst(sys_rst_pixel),
        .tmds_in(tmds_10b[0]),
        .tmds_out(tmds_signal[0])
    );

    OBUFDS OBUFDS_blue (.I(tmds_signal[0]), .O(hdmi_tx_p[0]), .OB(hdmi_tx_n[0]));
    OBUFDS OBUFDS_green(.I(tmds_signal[1]), .O(hdmi_tx_p[1]), .OB(hdmi_tx_n[1]));
    OBUFDS OBUFDS_red  (.I(tmds_signal[2]), .O(hdmi_tx_p[2]), .OB(hdmi_tx_n[2]));
    OBUFDS OBUFDS_clock(.I(clk_pixel), .O(hdmi_clk_p), .OB(hdmi_clk_n));

    // debug leds (see top)
    assign led[0] = hdmi_underflow;
    assign led[1] = animation_error;
    assign led[2] = animation_fifo_overflow;
    assign led[3] = animation_fifo_underflow;
    assign led[4] = jfa_seed_table_overflow;
    assign led[5] = source_loaded;
    assign led[6] = target_loaded;
    assign led[7] = !sonify_ready && !sys_rst_controller;
    assign led[8] = sonify_finished;
    assign led[9] = camera_configured;
    assign led[10] = camera_capturing;
    assign led[11] = load_overflowed;
    assign led[12] = 0;
    assign led[13] = display_valid;
    assign led[14] = ddr3_calib_complete;
    assign led[15] = lab06_clk_locked && clk_pixel_locked;

endmodule

`default_nettype wire
