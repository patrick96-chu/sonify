/* Patrick Chu (p96chu)

In-flight missing seeds being prefetched.

2 cycle latency on lookups to match other tables in jfa_seed_table
*/

`timescale 1ns / 1ps
`default_nettype none

module jfa_miss_table (
    input   wire        clk_i,
    input   wire        rst_i,

    input   wire [15:0] lookup_seed_i,
    output logic        lookup_hit_o,

    input   wire        insert_v_i,
    input   wire [15:0] insert_seed_i,

    input   wire        remove_v_i,
    input   wire [15:0] remove_seed_i,

    output logic        full_o,
    output logic        empty_o
);

    localparam MISS_DEPTH = 16;

    logic           [15:0] seeds_q [MISS_DEPTH-1:0], seeds_d [MISS_DEPTH-1:0];
    logic [MISS_DEPTH-1:0] valid_q, valid_d;

    logic [MISS_DEPTH-1:0] lookup_hit_q, lookup_hit_d;
    logic [MISS_DEPTH-1:0] remove_hit;
    logic [MISS_DEPTH-1:0] insert_sel;

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            valid_q      <= '0;
            lookup_hit_q <= '0;
            lookup_hit_o <= '0;

            full_o       <= '0;
            empty_o      <= 1'b1;
        end else begin
            valid_q      <= valid_d;
            lookup_hit_q <= lookup_hit_d;
            lookup_hit_o <= |lookup_hit_q;

            full_o       <= &valid_d;
            empty_o      <= ~(|valid_d);
        end

        seeds_q <= seeds_d;
    end

    always_comb begin
        // 2 parallel searches
        for (int i = 0; i < MISS_DEPTH; i++) begin
            lookup_hit_d[i] = valid_q[i] && (seeds_q[i] == lookup_seed_i);
            remove_hit[i]   = valid_q[i] && (seeds_q[i] == remove_seed_i);
        end

        // priority search
        insert_sel = '0;
        for (int i = 0; i < MISS_DEPTH; i++) begin
            if (!valid_q[i]) begin
                insert_sel[i] = 1'b1;
                break;
            end
        end
    end

    always_comb begin
        // table modifications
        valid_d = valid_q;
        seeds_d = seeds_q;

        for (int i = 0; i < MISS_DEPTH; i++) begin
            if (remove_v_i && remove_hit[i]) begin
                valid_d[i] = '0;
            end

            if (insert_v_i && insert_sel[i]) begin
                seeds_d[i] = insert_seed_i;
                valid_d[i] = 1'b1;
            end
        end
    end
endmodule

`default_nettype wire
