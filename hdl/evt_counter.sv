`default_nettype none
module evt_counter#(parameter MAX_COUNT = 65535, parameter WIDTH = 16) (
    input wire clk,
    input wire rst,
    input wire evt,
    output logic[WIDTH-1:0] count);
  always_ff @(posedge clk) begin
    count <= rst ? 0 : (evt ? (count == MAX_COUNT ? 0 : count + 1) : count);
  end
endmodule
`default_nettype wire