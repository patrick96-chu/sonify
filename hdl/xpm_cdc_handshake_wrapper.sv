/* Patrick Chu (p96chu)

XPM_CDC_HANDSHAKE wrapper. SRC is a pulse and DEST must accept. NO simulation version

*/

`timescale 1ns / 1ps
`default_nettype none

module xpm_cdc_handshake_wrapper #(
    parameter WIDTH = 1
) (
    input   wire             src_clk_i,
    input   wire             src_rst_i,
    input   wire             src_data_v_i,
    input   wire [WIDTH-1:0] src_data_i,
    output logic             src_error_o,

    input   wire             dst_clk_i,
    output logic             dst_data_v_o,
    output logic [WIDTH-1:0] dst_data_o
);

    logic             src_data_v_q, src_buf_data_v_q;
    logic [WIDTH-1:0] src_data_q, src_buf_data_q;
    logic             src_rcv;

    logic send_a;
    assign send_a = !src_rst_i && !src_rcv && src_buf_data_v_q && !src_data_v_q;
    assign src_error_o = src_data_v_i && src_buf_data_v_q && !send_a;

    always_ff @(posedge src_clk_i) begin
        if (src_rst_i) begin
            src_buf_data_v_q <= '0;
        end else begin
            if (send_a) begin
                src_buf_data_v_q <= '0;
                src_data_v_q     <= 1'b1;
                src_data_q       <= src_buf_data_q;
            end

            if (src_data_v_i && (!src_buf_data_v_q || send_a)) begin
                src_buf_data_v_q <= 1'b1;
                src_buf_data_q   <= src_data_v_i;
            end
        end

        if (src_rcv) begin
            src_data_v_q <= '0;
        end
    end

    // xpm_cdc_handshake: Bus Synchronizer with Full Handshake
    // Xilinx Parameterized Macro, version 2023.2

    xpm_cdc_handshake #(
        .DEST_EXT_HSK(0),
        .DEST_SYNC_FF(2),
        .SRC_SYNC_FF(2),
        .INIT_SYNC_FF(0),
        .SIM_ASSERT_CHK(1),
        .WIDTH(WIDTH)
    ) xpm_cdc_handshake_inst (
        .src_clk  (src_clk_i),
        .src_in   (src_data_q),
        .src_send (src_data_v_q),
        .src_rcv  (src_rcv),

        .dest_clk (dst_clk_i),
        .dest_out (dst_data_o),
        .dest_req (dst_data_v_o),
        .dest_ack ('0)
    );

    // End of xpm_cdc_handshake_inst instantiation

endmodule

`default_nettype wire

// instantiation template
/*
    xpm_cdc_handshake_wrapper #(
        .WIDTH()
    ) [NAME] (
        .src_clk_i   (),
        .src_rst_i   (),
        .src_data_v_i(),
        .src_data_i  (),
        .src_error_o (),

        .dst_clk_i   (),
        .dst_data_v_o(),
        .dst_data_o  ()
    );
*/
