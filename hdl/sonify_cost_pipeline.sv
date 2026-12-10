// Bing-Dong Liu (bingdong)

`timescale 1ns / 1ps
`default_nettype none

module sonify_cost_pipeline (
    input wire logic        clk_i,
    input wire logic        rst_i,
    input wire logic        valid_i,
    input wire logic [15:0] src_id_i,
    input wire logic [15:0] dst_id_i,
    input wire logic [23:0] src_rgb_i,
    input wire logic [23:0] dst_rgb_i,
    output logic           valid_o,
    output logic [18:0]  cost_o
);
    logic [3:0] valid_q;
    logic [8:0] src_x, dst_x, src_x_q, dst_x_q;
    logic [7:0] src_y, dst_y, src_y_q, dst_y_q;
    logic [23:0] src_rgb_q, dst_rgb_q;
    logic signed [9:0] dx_q;
    logic signed [8:0] dy_q, dr_q, dg_q, db_q;
    logic [19:0] dx_sq_q;
    logic [17:0] dy_sq_q, dr_sq_q, dg_sq_q, db_sq_q;
    assign valid_o = !rst_i && valid_q[3];

    sonify_id_to_xy source_xy (.pixel_id_i(src_id_i), .x_o(src_x), .y_o(src_y));
    sonify_id_to_xy target_xy (.pixel_id_i(dst_id_i), .x_o(dst_x), .y_o(dst_y));

    always_ff @(posedge clk_i) begin
        if (rst_i) valid_q <= 0;
        else valid_q <= {valid_q[2:0], valid_i};
        src_x_q <= src_x;
        dst_x_q <= dst_x;
        src_y_q <= src_y;
        dst_y_q <= dst_y;
        src_rgb_q <= src_rgb_i;
        dst_rgb_q <= dst_rgb_i;
        dx_q <= $signed({1'b0, src_x_q}) - $signed({1'b0, dst_x_q});
        dy_q <= $signed({1'b0, src_y_q}) - $signed({1'b0, dst_y_q});
        dr_q <= $signed({1'b0, src_rgb_q[23:16]}) - $signed({1'b0, dst_rgb_q[23:16]});
        dg_q <= $signed({1'b0, src_rgb_q[15:8]}) - $signed({1'b0, dst_rgb_q[15:8]});
        db_q <= $signed({1'b0, src_rgb_q[7:0]}) - $signed({1'b0, dst_rgb_q[7:0]});
        dx_sq_q <= dx_q * dx_q;
        dy_sq_q <= dy_q * dy_q;
        dr_sq_q <= dr_q * dr_q;
        dg_sq_q <= dg_q * dg_q;
        db_sq_q <= db_q * db_q;
        cost_o <= 19'(dx_sq_q + dy_sq_q + dr_sq_q + dg_sq_q + db_sq_q);
    end
endmodule

`default_nettype wire
