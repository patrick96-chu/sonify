`timescale 1ns / 1ps
`default_nettype none

// takes the next full frame (reduced) after capture, write to fifo
module frame_capture #(parameter int WIDTH = 320, parameter int HEIGHT = 180)(
    input wire clk,
    input wire rst,
    input wire capture,
    input wire [10:0] h_count,
    input wire [9:0] v_count,
    input wire [7:0] data [3],
    input wire data_v,
    output logic [39:0] d_in,
    output logic wr_en,
    output logic busy,
    output logic done
);
    logic waiting, first, last, take;
    assign first = (h_count == 0 && v_count == 0);
    assign last = (h_count == WIDTH - 1 && v_count == HEIGHT - 1);
    assign take = data_v && (busy || ((waiting || capture) && first));
    logic [15:0] idx;
    always_ff @(posedge clk) begin
        if (rst) begin
            waiting <= 0;
            busy <= 0;
            wr_en <= 0;
            done <= 0;
            idx <= 0;
        end else begin
            wr_en <= take;
            done <= take && last;
            if (capture && !busy) waiting <= 1;
            if (take) begin
                waiting <= 0;
                busy <= !last;
                idx <= first ? 1 : idx + 1;
                d_in <= {first ? 16'b0 : idx, data[2], data[1], data[0]};
            end
        end
    end
endmodule

`default_nettype wire
