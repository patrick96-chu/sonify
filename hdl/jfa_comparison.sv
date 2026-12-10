/* Patrick Chu (p96chu)

Chooses closest seed out of 9 candidates.
Stage 1: calculate distance
Stage 2: compare and select
*/

`timescale 1ns / 1ps
`default_nettype none

module jfa_comparison #(
    DATA_WIDTH     = 48
) (
    input   wire                  clk_i,

    input   wire                  candidates_v_i,
    input   wire signed    [11:0] center_x_i,               // global coordinate of center candidate
    input   wire signed    [10:0] center_y_i,               // global coordinate of center candidate
    input   wire [DATA_WIDTH-1:0] candidates_i [8:0],
    output logic                  best_seed_v_o,
    output logic           [15:0] best_seed_o

);
    logic [6:0] valid_q;
    // stage 1: distance calculation
    logic [33:0] distances_q [8:0];
    logic [15:0] seeds_q [8:0];

    always_ff @(posedge clk_i) begin
        valid_q <= {valid_q[5:0], candidates_v_i};
    end
    assign best_seed_v_o = valid_q[6];
    assign best_seed_o = selection[3].seed_q[0];

    for (genvar c = 0; c < 9; c++) begin : distance
        logic signed [16:0] dx_q;
        logic signed [15:0] dy_q;
        (* use_dsp = "yes" *) logic [33:0] dx_sq_q;
        (* use_dsp = "yes" *) logic [31:0] dy_sq_q;
        logic [15:0] seed_q, seed_q2;
        logic seed_valid_q, seed_valid_q2;

        always_ff @(posedge clk_i) begin
            dx_q <= $signed({center_x_i, 5'b0}) - $signed({1'b0, candidates_i[c][16+:16]});
            dy_q <= $signed({center_y_i, 5'b0}) - $signed({1'b0, candidates_i[c][32+:15]});
            seed_q <= candidates_i[c][15:0];
            seed_valid_q <= candidates_i[c][47];
            dx_sq_q <= dx_q * dx_q;
            dy_sq_q <= dy_q * dy_q;
            seed_q2 <= seed_q;
            seed_valid_q2 <= seed_valid_q;
            distances_q[c] <= seed_valid_q2 ? dx_sq_q + {2'b0, dy_sq_q} : '1;
            seeds_q[c] <= seed_q2;
        end
    end

    for (genvar level = 0; level < 4; level++) begin : selection
        localparam INPUTS = (9+(1<<level)-1)>>level;
        localparam OUTPUTS = (INPUTS+1)/2;
        logic [33:0] dist_in [INPUTS-1:0];
        logic [15:0] seed_in [INPUTS-1:0];
        logic [33:0] dist_q [OUTPUTS-1:0];
        logic [15:0] seed_q [OUTPUTS-1:0];
        for (genvar i = 0; i < INPUTS; i++) begin : inputs
            if (level == 0) begin : first
                assign dist_in[i] = distances_q[i];
                assign seed_in[i] = seeds_q[i];
            end else begin : later
                assign dist_in[i] = selection[level-1].dist_q[i];
                assign seed_in[i] = selection[level-1].seed_q[i];
            end
        end
        for (genvar pair = 0; pair < OUTPUTS; pair++) begin : pairs
            if (2*pair+1 < INPUTS) begin : compare
                always_ff @(posedge clk_i) begin
                    if (dist_in[2*pair+1] < dist_in[2*pair]) begin
                        dist_q[pair] <= dist_in[2*pair+1];
                        seed_q[pair] <= seed_in[2*pair+1];
                    end else begin
                        dist_q[pair] <= dist_in[2*pair];
                        seed_q[pair] <= seed_in[2*pair];
                    end
                end
            end else begin : carry
                always_ff @(posedge clk_i) begin
                    dist_q[pair] <= dist_in[2*pair];
                    seed_q[pair] <= seed_in[2*pair];
                end
            end
        end
    end
endmodule

`default_nettype wire
