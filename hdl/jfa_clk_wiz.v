`timescale 1ps/1ps

// 100 -> 180 mhz
module jfa_clk_wiz (
  output        clk_jfa,
  input         reset,
  output        locked,
  input         clk_in
 );
  wire clk_jfa_jfa_clk_wiz;
  wire clkfbout_jfa_clk_wiz;
  wire clkfbout_buf_jfa_clk_wiz;

  MMCME2_ADV
  #(.BANDWIDTH            ("OPTIMIZED"),
    .CLKOUT4_CASCADE      ("FALSE"),
    .COMPENSATION         ("ZHOLD"),
    .STARTUP_WAIT         ("FALSE"),
    .DIVCLK_DIVIDE        (1),
    .CLKFBOUT_MULT_F      (9.000),
    .CLKFBOUT_PHASE       (0.000),
    .CLKFBOUT_USE_FINE_PS ("FALSE"),
    .CLKOUT0_DIVIDE_F     (5.000),
    .CLKOUT0_PHASE        (0.000),
    .CLKOUT0_DUTY_CYCLE   (0.500),
    .CLKOUT0_USE_FINE_PS  ("FALSE"),
    .CLKIN1_PERIOD        (10.000))
  mmcm_adv_inst (
    .CLKFBOUT            (clkfbout_jfa_clk_wiz),
    .CLKFBOUTB           (),
    .CLKOUT0             (clk_jfa_jfa_clk_wiz),
    .CLKOUT0B            (),
    .CLKOUT1             (),
    .CLKOUT1B            (),
    .CLKOUT2             (),
    .CLKOUT2B            (),
    .CLKOUT3             (),
    .CLKOUT3B            (),
    .CLKOUT4             (),
    .CLKOUT5             (),
    .CLKOUT6             (),
    .CLKFBIN             (clkfbout_buf_jfa_clk_wiz),
    .CLKIN1              (clk_in),
    .CLKIN2              (1'b0),
    .CLKINSEL            (1'b1),
    .DADDR               (7'h0),
    .DCLK                (1'b0),
    .DEN                 (1'b0),
    .DI                  (16'h0),
    .DO                  (),
    .DRDY                (),
    .DWE                 (1'b0),
    .PSCLK               (1'b0),
    .PSEN                (1'b0),
    .PSINCDEC            (1'b0),
    .PSDONE              (),
    .LOCKED              (locked),
    .CLKINSTOPPED        (),
    .CLKFBSTOPPED        (),
    .PWRDWN              (1'b0),
    .RST                 (reset));

  BUFG clkf_buf
   (.O (clkfbout_buf_jfa_clk_wiz),
    .I (clkfbout_jfa_clk_wiz));

  BUFG clkout1_buf
   (.O   (clk_jfa),
    .I   (clk_jfa_jfa_clk_wiz));
endmodule
