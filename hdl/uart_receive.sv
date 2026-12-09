`timescale 1ns / 1ps
`default_nettype none
 
module uart_receive
  #(
    parameter INPUT_CLOCK_FREQ = 100_000_000,
    parameter BAUD_RATE = 9600
    )
   (
    input wire 	       clk,
    input wire 	       rst,
    input wire 	       din,
    output logic       dout_valid,
    output logic [7:0] dout
    );
  localparam CYCLES = INPUT_CLOCK_FREQ/BAUD_RATE;
  localparam CHECK = CYCLES/2 - 1;
  localparam SZ = $clog2(CYCLES);
  logic [SZ:0] counter;
  logic [3:0] count;
 
  typedef enum {
    IDLE = 0,
    START = 1,
    DATA = 2,
    STOP = 3,
    TRANSMIT = 4
  } uart_state;
 
  // note: for the online checker, don't rename this variable
  uart_state state;
 
  always_ff @(posedge clk) begin
    counter <= (counter == CYCLES - 1) ? 0 : counter + 1;
    if (rst) begin
        dout_valid <= 0;
        state <= IDLE;
    end else if (state == IDLE) begin
        dout_valid <= 0;
        if (din == 0) begin
            counter <= 0;
            state <= START;
        end
    end else if (state == TRANSMIT) begin
        dout_valid <= 1;
        state <= IDLE;
    end else if (counter == CHECK) begin
        if (state == START) begin
            if (din == 0) begin
                count <= 0;
                state <= DATA;
            end else begin
                state <= IDLE;
            end
        end else if (state == DATA) begin
            dout <= {din, dout[7:1]};
            if (count == 7) begin
                state <= STOP;
            end else begin
                count <= count + 1;
            end
        end else if (state == STOP) begin
            if (din == 0) begin
                state <= IDLE;
            end else begin
                state <= TRANSMIT;
            end
        end
    end
  end
 
endmodule // uart_receive
 
`default_nettype wire