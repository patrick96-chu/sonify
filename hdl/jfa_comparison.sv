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

    logic candidates_v_q;

    // stage 1: distance calculation
    logic [33:0] distances_q [8:0];
    logic [15:0] seeds_q [8:0];

    genvar c;
    generate
        for (c = 0; c < 9; c++) begin
            logic signed [16:0] dx;
            logic signed [15:0] dy;

            assign dx = $signed({center_x_i, 5'b0}) - $signed({1'b0, candidates_i[c][16 +: 16]});
            assign dy = $signed({center_y_i, 5'b0}) - $signed({1'b0, candidates_i[c][32 +: 15]});

            always_ff @(posedge clk_i) begin
                distances_q[c]  <= candidates_i[c][47] ? (dx * dx + dy * dy) : 34'(-1); // TODO: may truncate lower bits if this ends up being too expensive
                seeds_q[c]      <= candidates_i[c][0 +: 16];
            end
        end
    endgenerate

    // stage 2: selection
    // TODO: may fail timing
    logic [15:0] best_seed_q, best_seed_d;
    logic [33:0] best_dist_q, best_dist_d;
    always_comb begin
        best_seed_d = seeds_q[0];
        best_dist_d = distances_q[0];

        for (int i = 1; i < 9; i++) begin
            if (distances_q[i] < best_dist_d) begin
                best_dist_d = distances_q[i];
                best_seed_d = seeds_q[i];
            end
        end
    end

    always_ff @(posedge clk_i) begin
        candidates_v_q <= candidates_v_i;
        best_seed_v_o <= candidates_v_q;
        best_seed_o <= best_seed_d;
    end
endmodule
