module uart_transmit#(parameter INPUT_CLOCK_FREQ = 100000000, parameter BAUD_RATE = 57600)(
    input wire clk,
    input wire rst,
    input wire [7:0] din,
    input wire trigger,
    output logic busy,
    output logic dout);
  localparam CYCLES = INPUT_CLOCK_FREQ/BAUD_RATE;
  localparam SZ = $clog2(CYCLES);
  logic [SZ:0] counter;
  logic [7:0] in_store;
  logic [3:0] count;
  always_ff @(posedge clk) begin
    counter <= (counter == CYCLES - 1) ? 0 : counter + 1;
    if (rst) begin
        busy <= 0;
        dout <= 1;
    end else if (trigger && !busy) begin
        count <= 0;
        counter <= 0;
        busy <= 1;
        dout <= 0;
        in_store <= din;
    end else if (busy && counter == CYCLES - 1) begin
        if (count < 8) begin
            dout <= in_store[0];
            in_store <= {in_store[0], in_store[7:1]};
        end else if (count == 8) begin
            dout <= 1;
        end else begin
            busy <= 0;
        end
        count <= count + 1;
    end
  end
endmodule