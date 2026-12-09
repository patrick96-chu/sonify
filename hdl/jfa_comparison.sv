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

    logic candidates_v_q, candidates_v_q2;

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

    // stage 2: selection among blocks of 3
    logic [15:0] block_best_seed_q [2:0], block_best_seed_d [2:0];
    logic [33:0] block_best_dist_q [2:0], block_best_dist_d [2:0];
    always_comb begin
        for (int b = 0; b < 3; b++) begin
            block_best_seed_d[b] = seeds_q[3*b];
            block_best_dist_d[b] = distances_q[3*b];

            for (int i = 1; i < 3; i++) begin
                if (distances_q[3*b+i] < block_best_dist_d[b]) begin
                    block_best_dist_d[b] = distances_q[3*b+i];
                    block_best_seed_d[b] = seeds_q[3*b+i];
                end
            end
        end
    end

    // stage 3: selection global
    logic [15:0] best_seed_q, best_seed_d;
    logic [33:0] best_dist_q, best_dist_d;
    always_comb begin
        best_seed_d = block_best_seed_q[0];
        best_dist_d = block_best_dist_q[0];

        for (int i = 1; i < 3; i++) begin
            if (block_best_dist_q[i] < best_dist_d) begin
                best_dist_d = block_best_dist_q[i];
                best_seed_d = block_best_seed_q[i];
            end
        end
    end

    always_ff @(posedge clk_i) begin
        block_best_seed_q <= block_best_seed_d;
        block_best_dist_q <= block_best_dist_d;

        candidates_v_q    <= candidates_v_i;
        candidates_v_q2   <= candidates_v_q;
        best_seed_v_o     <= candidates_v_q2;
        best_seed_o       <= best_seed_d;
    end
endmodule
