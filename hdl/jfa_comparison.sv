/* Patrick Chu (p96chu)

Chooses closest seed out of 9 candidates.
Stage 1: sub
Stage 2: pre-DSP input reg
Stage 3: square
Stage 4: add
Stage 5: compare and select blocks of 3
Stage 6: compare and select across blocks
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

    pipeliner #(
        .WIDTH(1),
        .STAGES(6)
    ) valid_pipe (
        .clk_i,
        .rst_i('0),
        .data_d(candidates_v_i),
        .data_q(best_seed_v_o)
    );

    // stage 1-4: distance calculation
    logic [33:0] distances_q [8:0];
    logic [15:0] seeds_q [8:0];

    genvar c;
    generate
        for (c = 0; c < 9; c++) begin
            logic signed [16:0] dx_q, dx_q2;
            logic signed [15:0] dy_q, dy_q2;
            (* use_dsp = "yes" *) logic [33:0] dx_sq_q;
            (* use_dsp = "yes" *) logic [31:0] dy_sq_q;

            logic [15:0] seed_q;
            logic seed_valid_q;

            pipeliner #(
                .WIDTH(17),
                .STAGES(3)
            ) seed_pipe (
                .clk_i,
                .rst_i(1'b0),
                .data_d({candidates_i[c][47], candidates_i[c][15:0]}),
                .data_q({seed_valid_q, seed_q})
            );

            always_ff @(posedge clk_i) begin
                dx_q <= $signed({center_x_i, 5'b0}) - $signed({1'b0, candidates_i[c][16+:16]});
                dy_q <= $signed({center_y_i, 5'b0}) - $signed({1'b0, candidates_i[c][32+:15]});

                dx_q2 <= dx_q;
                dy_q2 <= dy_q;

                dx_sq_q <= dx_q2 * dx_q2;
                dy_sq_q <= dy_q2 * dy_q2;

                distances_q[c] <= seed_valid_q ? dx_sq_q + {2'b0, dy_sq_q} : '1;
                seeds_q[c] <= seed_q;
            end
        end
    endgenerate

    // stage 5: selection among blocks of 3
    logic [15:0] block_best_seed_q [2:0], block_best_seed_d [2:0];
    logic [33:0] block_best_dist_q [2:0], block_best_dist_d [2:0];
    always_comb begin
        for (int b = 0; b < 3; b++) begin
            if (distances_q[3*b] <= distances_q[3*b+1] && distances_q[3*b] <= distances_q[3*b+2]) begin
                block_best_seed_d[b] = seeds_q[3*b];
                block_best_dist_d[b] = distances_q[3*b];
            end else if (distances_q[3*b+1] <= distances_q[3*b+2]) begin
                block_best_seed_d[b] = seeds_q[3*b+1];
                block_best_dist_d[b] = distances_q[3*b+1];
            end else begin
                block_best_seed_d[b] = seeds_q[3*b+2];
                block_best_dist_d[b] = distances_q[3*b+2];
            end
        end
    end

    // stage 6: selection global
    logic [15:0] best_seed_d;
    always_comb begin
        if (block_best_dist_q[0] <= block_best_dist_q[1] && block_best_dist_q[0] <= block_best_dist_q[2]) begin
            best_seed_d = block_best_seed_q[0];
        end else if (block_best_dist_q[1] <= block_best_dist_q[2]) begin
            best_seed_d = block_best_seed_q[1];
        end else begin
            best_seed_d = block_best_seed_q[2];
        end
    end

    always_ff @(posedge clk_i) begin
        block_best_seed_q <= block_best_seed_d;
        block_best_dist_q <= block_best_dist_d;

        best_seed_o       <= best_seed_d;
    end
endmodule

`default_nettype wire
