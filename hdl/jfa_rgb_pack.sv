/* Patrick Chu (p96chu)

Packs one RGB888 per cycle into 128-bit word for DRAM storage.

*/

`timescale 1ns / 1ps
`default_nettype none

module jfa_rgb_pack (
    input   wire        clk_i,
    input   wire        rst_i,

    input   wire        rgb_v_i,
    input   wire [23:0] rgb_i,

    output logic        word_v_o,
    output logic[127:0] word_o
);

    logic [95:0] shift_reg_q;
    logic  [2:0] count_q;

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            count_q <= '0;
        end else begin
            if (rgb_v_i) begin
                shift_reg_q <= {rgb_i, shift_reg_q[95:24]};
                count_q     <= (count_q == 3'd4) ? '0 : count_q + 3'(1);
            end
        end
    end

    assign word_v_o = !rst_i && (count_q == 3'd4) && rgb_v_i;
    assign word_o = {8'b0, rgb_i, shift_reg_q};
endmodule

`default_nettype wire
