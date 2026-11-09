`timescale 1ns / 1ps
`default_nettype none
 
module tmds_encoder(
        input wire clk,
        input wire rst,
        input wire [7:0] video_data,  // video data (red, green or blue)
        input wire [1:0] control,   //for blue set to {vs,hs}, else will be 0
        input wire video_enable,    //choose between control (0) or video (1)
        output logic [9:0] tmds
    );
    logic [8:0] q_m;
    logic signed [4:0] cnt;
    logic [4:0] n1, n0;
 
    tm_choice mtm(
        .d(video_data),
        .q_m(q_m)
    );

  always_comb begin
    n1 = 0;
    n0 = 0;
    for (int i = 0; i < 8; ++i) begin
        if (q_m[i] == 0) begin
            n0 += 1;
        end else begin
            n1 += 1;
        end
    end
  end
 
  always_ff @(posedge clk) begin
    if (rst) begin
        cnt <= 0;
    end else if (!video_enable) begin
        cnt <= 0;
        case (control)
            2'b00: tmds <= 10'b1101010100;
            2'b01: tmds <= 10'b0010101011;
            2'b10: tmds <= 10'b0101010100;
            2'b11: tmds <= 10'b1010101011;
        endcase
    end else begin
        if (cnt == 0 || n1 == n0) begin
            tmds[9] <= ~q_m[8];
            tmds[8] <= q_m[8];
            tmds[7:0] <= (q_m[8]) ? q_m[7:0] : ~q_m[7:0];
            if (q_m[8] == 0) begin
                cnt <= cnt + n0 - n1;
            end else begin
                cnt <= cnt + n1 - n0;
            end
        end else if ((cnt > 0 && n1 > n0) || (cnt < 0 && n0 > n1)) begin
            tmds[9] <= 1;
            tmds[8] <= q_m[8];
            tmds[7:0] <= ~q_m[7:0];
            cnt <= cnt + 2*q_m[8] + (n0 - n1);
        end else begin
            tmds[9] <= 0;
            tmds[8] <= q_m[8];
            tmds[7:0] <= q_m[7:0];
            cnt <= cnt - 2*(1 - q_m[8]) + (n1 - n0);
        end
    end
  end
 
endmodule
 
`default_nettype wire