// Bing-Dong Liu (bingdong)

`timescale 1ns / 1ps
`default_nettype none

module sonify_batch_sampler (
    input  logic        clk_i,
    input  logic        rst_i,
    input  logic        ready_i,
    output logic        valid_o,
    output logic [15:0] pixel_id_o,
    output logic        last_o
);
    typedef enum logic [1:0] {
        FETCH,
        CHECK,
        HOLD
    } state_t;
    state_t        state_q;
    logic   [15:0] accepted_ids_q [0:31];
    logic   [15:0] candidate_q;
    logic   [4:0]  count_q;
    logic   [4:0]  scan_q;
    logic          sample_valid;
    logic          sample_ready;
    logic   [15:0] sample_id;
    assign sample_ready = !rst_i && (state_q == FETCH);
    assign valid_o = !rst_i && (state_q == HOLD);
    assign pixel_id_o = candidate_q;
    assign last_o = valid_o && (count_q == 31);

    sonify_pixel_sampler sampler (
        .clk_i      (clk_i),
        .rst_i      (rst_i),
        .ready_i    (sample_ready),
        .valid_o    (sample_valid),
        .pixel_id_o (sample_id)
    );

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            state_q <= FETCH;
            count_q <= 0;
            scan_q <= 0;
        end else begin
            case (state_q)
                FETCH: begin
                    if (sample_valid && sample_ready) begin
                        candidate_q <= sample_id;
                        scan_q <= 0;
                        if (count_q == 0) begin
                            state_q <= HOLD;
                        end else begin
                            state_q <= CHECK;
                        end
                    end
                end
                CHECK: begin
                    if (candidate_q == accepted_ids_q[scan_q]) begin
                        state_q <= FETCH;
                    end else if (scan_q == count_q - 5'd1) begin
                        state_q <= HOLD;
                    end else begin
                        scan_q <= scan_q + 1;
                    end
                end
                HOLD: begin
                    if (valid_o && ready_i) begin
                        accepted_ids_q[count_q] <= candidate_q;
                        if (count_q == 31) begin
                            count_q <= 0;
                        end else begin
                            count_q <= count_q + 1;
                        end
                        state_q <= FETCH;
                    end
                end
                default: begin
                    state_q <= FETCH;
                end
            endcase
        end
    end
endmodule

`default_nettype wire