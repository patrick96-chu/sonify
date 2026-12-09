// Bing-Dong Liu (bingdong)

`timescale 1ns / 1ps
`default_nettype none

module sonify_pair_sampler (
    input  logic        clk_i,
    input  logic        rst_i,
    input  logic        ready_i,
    output logic        valid_o,
    output logic [15:0] id_a_o,
    output logic [15:0] id_b_o
);
    typedef enum logic [1:0] {
        GET_A,
        GET_B,
        HOLD_PAIR
    } state_t;
    state_t        state_q;
    logic   [15:0] sample_id;
    logic          sample_valid;
    logic          sample_ready;

    sonify_pixel_sampler pixel_sampler_inst (
        .clk_i      (clk_i),
        .rst_i      (rst_i),
        .ready_i    (sample_ready),
        .valid_o    (sample_valid),
        .pixel_id_o (sample_id)
    );
    assign sample_ready = !rst_i &&
                          ((state_q == GET_A) || (state_q == GET_B));
    assign valid_o = !rst_i && (state_q == HOLD_PAIR);

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            state_q <= GET_A;
            id_a_o <= 0;
            id_b_o <= 0;
        end else begin
            case (state_q)
                GET_A: begin
                    if (sample_valid && sample_ready) begin
                        id_a_o <= sample_id;
                        state_q <= GET_B;
                    end
                end
                GET_B: begin
                    if (sample_valid && sample_ready &&
                        (sample_id != id_a_o)) begin
                        id_b_o <= sample_id;
                        state_q <= HOLD_PAIR;
                    end
                end
                HOLD_PAIR: begin
                    if (valid_o && ready_i) begin
                        state_q <= GET_A;
                    end
                end
                default: state_q <= GET_A;
            endcase
        end
    end
endmodule

`default_nettype wire