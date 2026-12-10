/* Patrick Chu (p96chu)

Content-addressable memory (CAM) mapping seedID[15:0] to {RGB[71:48], valid[47], Y[46:32], X[31:16], seedID[15:0]}.
Resets upon new tile.
Lookup guaranteed 2 cycle latency. Invalid dout on missing seed.
*/

`timescale 1ns / 1ps
`default_nettype none

module jfa_seed_cam #(
    CAM_SIZE = 16
) (
    input   wire        clk_i,

    input   wire        rst_i,

    input   wire [15:0] addr_i,
    input   wire [15:0] write_addr_i,
    input   wire        wen_i,
    input   wire [54:0] din_i,      // {RGB[54:31], Y[30:16], X[15:0]}

    output logic [71:0] dout_o,     // {RGB[71:48], valid[47], Y[46:32], X[31:16], seedID[15:0]}
    output logic        full_o,
    output logic        error_o
);

    localparam LOG_CAM_SIZE = $clog2(CAM_SIZE);

    logic [LOG_CAM_SIZE:0] count_q;
    logic           [71:0] mem_q [CAM_SIZE-1:0], mem_d [CAM_SIZE-1:0];
    logic   [CAM_SIZE-1:0] lookup_match_q, lookup_match_d;

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            for (int i = 0; i < CAM_SIZE; i++) begin
                mem_q[i][47] <= '0;
            end
            count_q         <= '0;
            lookup_match_q  <= '0;
            dout_o          <= '0;
        end else begin
            mem_q           <= mem_d;
            count_q         <= (wen_i && !write_hit && !full_o) ? (count_q + (LOG_CAM_SIZE+1)'(1)) : count_q;
            lookup_match_q  <= lookup_match_d;
            dout_o          <= dout_d;
        end

    end

    logic write_hit;
    logic [71:0] dout_d;

    assign full_o = count_q == (LOG_CAM_SIZE+1)'(CAM_SIZE);

    always_comb begin
        error_o = '0;

        mem_d = mem_q;
        dout_d = '0;

        // lookup
        lookup_match_d = '0;
        write_hit = '0;

        for (int i = 0; i < CAM_SIZE; i++) begin
            if (mem_q[i][15:0] == addr_i && mem_q[i][47]) begin
                lookup_match_d[i] = 1'b1;
            end

            if (mem_q[i][15:0] == write_addr_i && mem_q[i][47]) begin
                write_hit = 1'b1;
            end
            dout_d |= mem_q[i] & {72{lookup_match_q[i]}};
        end

        // write
        if (wen_i) begin
            if (write_hit || full_o) begin
                error_o = 1'b1;
            end else begin
                mem_d[count_q[LOG_CAM_SIZE-1:0]] = {din_i[54:31], 1'b1, din_i[30:0], write_addr_i};
            end
        end
    end
endmodule

`default_nettype wire
