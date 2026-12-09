/* Patrick Chu (p96chu)

XPM_CDC_SINGLE wrapper. NO simulation version

*/

`timescale 1ns / 1ps
`default_nettype none

module xpm_cdc_single_wrapper #(
    parameter SRC_INPUT_REG = 0
) (
    input   wire src_clk_i,
    input   wire src_data_i,
    input   wire dst_clk_i,
    output logic dst_data_o
);

    // xpm_cdc_single: Single-bit Synchronizer
    // Xilinx Parameterized Macro, version 2023.2

    xpm_cdc_single #(
        .DEST_SYNC_FF(2),
        .INIT_SYNC_FF(0),
        .SIM_ASSERT_CHK(1),
        .SRC_INPUT_REG(SRC_INPUT_REG)
    ) xpm_cdc_single_inst (
        .dest_out(dst_data_o),
        .dest_clk(dst_clk_i),
        .src_clk (src_clk_i),
        .src_in  (src_data_o)
    );

    // End of xpm_cdc_single_inst instantiation

endmodule

`default_nettype wire

// instantiation template
/*
    xpm_cdc_single_wrapper #(
        .SRC_INPUT_REG()
    ) [NAME] (
        .src_clk_i (),
        .src_data_i(),
        .dst_clk_i (),
        .dst_data_o()
    );
*/
