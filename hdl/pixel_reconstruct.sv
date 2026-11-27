`timescale 1ns / 1ps
`default_nettype none

module pixel_reconstruct
    #(
        parameter HCOUNT_WIDTH = 11,
        parameter VCOUNT_WIDTH = 10
    )
    (
     input wire                         clk,
     input wire                         rst,
     input wire                         camera_pclk,
     input wire                         camera_h_sync,
     input wire                         camera_v_sync,
     input wire [7:0]                   camera_data,
     output logic                       pixel_valid,
     output logic [HCOUNT_WIDTH-1:0]    pixel_h_count,
     output logic [VCOUNT_WIDTH-1:0]    pixel_v_count,
     output logic [15:0]                pixel_data
     );
    // your code here! and here's a handful of logics that you may find helpful to utilize.

    // previous value of PCLK
    logic  pclk_prev;
    // can be assigned combinationally:
    //  true when pclk transitions from 0 to 1
    logic camera_sample_valid;
    assign camera_sample_valid = !pclk_prev && camera_pclk && camera_h_sync && camera_v_sync;
    // previous value of camera data, from last valid sample!
    // should NOT update on every cycle of clk, only
    // when samples are valid.
    logic last_sampled_hs;
    logic [7:0] last_sampled_data;
    // flag indicating whether the last byte has been transmitted or not.
    logic half_pixel_ready;

    always_ff@(posedge clk) begin
        if (rst) begin
            pclk_prev <= 0;
            last_sampled_hs <= 0;
            pixel_valid <= 0;
            pixel_h_count <= 0;
            pixel_v_count <= 0;
            half_pixel_ready <= 0;
        end else begin
            if (!pclk_prev && camera_pclk) begin
                last_sampled_hs <= camera_h_sync && camera_v_sync;
                if (!camera_h_sync || !camera_v_sync) begin
                    half_pixel_ready <= 0;
                    pixel_h_count <= 0;
                    if (!camera_v_sync) begin
                        pixel_v_count <= 0;
                    end else if (last_sampled_hs) begin
                        pixel_v_count <= pixel_v_count + 1;
                    end
                end
            end
            if (pixel_valid) begin
                pixel_h_count <= pixel_h_count + 1;
            end
            pclk_prev <= camera_pclk;
            if(camera_sample_valid) begin
                if (half_pixel_ready) begin
                    half_pixel_ready <= 0;
                    pixel_data <= {last_sampled_data, camera_data};
                    pixel_valid <= 1;
                end else begin
                    half_pixel_ready <= 1;
                    last_sampled_data <= camera_data;
                    pixel_valid <= 0;
                end
            end else begin
                pixel_valid <= 0;
            end
        end
    end
endmodule

`default_nettype wire
