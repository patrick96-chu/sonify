/* Patrick Chu (p96chu)

Configurable stencil to take in seed (valid, ID, X, Y) one by one in raster order,
expose relevant 9 candidates for comparison

Supports step sizes 4, 2, 1
*/

`timescale 1ns / 1ps
`default_nettype none

module jfa_stencil #(
    MAX_TILE_WIDTH = 64,
    DATA_WIDTH     = 48
) (
    input   wire                  clk_i,
    input   wire                  rst_i,

    input   wire                  new_tile_i,
    input   wire            [1:0] step_size_i,
    input   wire                  seed_data_v_i,
    input   wire [DATA_WIDTH-1:0] seed_data_i,
    output logic [DATA_WIDTH-1:0] candidate_data_o [8:0]
);

    // typedef logic [DATA_WIDTH-1:0] seed_data_t;

    // seed_data_t seed_data_0_0_q, seed_data_0_1_q, seed_data_0_2_q,
    //             seed_data_1_0_q, seed_data_1_1_q, seed_data_1_2_q,
    //             seed_data_2_0_q, seed_data_2_1_q, seed_data_2_2_q;


    always_ff @(posedge clk_i) begin
        // seed_data_2_2_q <= seed_data_v_i ? seed_data_i : seed_data_2_2_q;
        candidate_data_o[0] <= seed_data_v_i ? seed_data_i : candidate_data_o[0];
    end

    variable_shift_delay #(
        .DATA_WIDTH
    ) vsd_2_1 (
        .clk_i,
        .step_size_i,
        .data_v_i(seed_data_v_i),
        // .data_d_i(seed_data_2_2_q),
        // .data_q_o(seed_data_2_1_q)
        .data_d_i(candidate_data_o[0]),
        .data_q_o(candidate_data_o[1])
    );

    variable_shift_delay #(
        .DATA_WIDTH
    ) vsd_2_0 (
        .clk_i,
        .step_size_i,
        .data_v_i(seed_data_v_i),
        .data_d_i(candidate_data_o[1]),
        .data_q_o(candidate_data_o[2])
    );

    variable_line_delay #(
        .MAX_TILE_WIDTH,
        .DATA_WIDTH
    ) vld_1 (
        .clk_i,
        .new_tile_i,
        .step_size_i,
        .data_v_i(seed_data_v_i),
        .data_d_i(candidate_data_o[2]),
        .data_q_o(candidate_data_o[3])
    );

    variable_shift_delay #(
        .DATA_WIDTH
    ) vsd_1_1 (
        .clk_i,
        .step_size_i,
        .data_v_i(seed_data_v_i),
        .data_d_i(candidate_data_o[3]),
        .data_q_o(candidate_data_o[4])
    );


    variable_shift_delay #(
        .DATA_WIDTH
    ) vsd_1_0 (
        .clk_i,
        .step_size_i,
        .data_v_i(seed_data_v_i),
        .data_d_i(candidate_data_o[4]),
        .data_q_o(candidate_data_o[5])
    );

    variable_line_delay #(
        .MAX_TILE_WIDTH,
        .DATA_WIDTH
    ) vld_0 (
        .clk_i,
        .new_tile_i,
        .step_size_i,
        .data_v_i(seed_data_v_i),
        .data_d_i(candidate_data_o[5]),
        .data_q_o(candidate_data_o[6])
    );

    variable_shift_delay #(
        .DATA_WIDTH
    ) vsd_0_1 (
        .clk_i,
        .step_size_i,
        .data_v_i(seed_data_v_i),
        .data_d_i(candidate_data_o[6]),
        .data_q_o(candidate_data_o[7])
    );


    variable_shift_delay #(
        .DATA_WIDTH
    ) vsd_0_0 (
        .clk_i,
        .step_size_i,
        .data_v_i(seed_data_v_i),
        .data_d_i(candidate_data_o[7]),
        .data_q_o(candidate_data_o[8])
    );

endmodule

/* verilator lint_off DECLFILENAME */
// supports up to delay of 4
module variable_shift_delay #(
    DATA_WIDTH = 48
) (
    input   wire                  clk_i,
    input   wire            [1:0] step_size_i,
    input   wire                  data_v_i,
    input   wire [DATA_WIDTH-1:0] data_d_i,
    output logic [DATA_WIDTH-1:0] data_q_o
);

    logic [DATA_WIDTH-1:0] data_qn [3:0];

    always_ff @(posedge clk_i) begin
        if (data_v_i) begin
            case (step_size_i)
                2'b11: begin // step size 4
                    data_qn[0] <= data_d_i;
                    data_qn[1] <= data_qn[0];
                    data_qn[2] <= data_qn[1];
                    data_qn[3] <= data_qn[2];
                end
                2'b01: begin // step size 2
                    data_qn[0] <= data_d_i;
                    data_qn[1] <= data_qn[0];
                    data_qn[2] <= data_qn[1];
                    data_qn[3] <= data_qn[0];
                end
                default: begin // step size 1
                    data_qn[0] <= data_d_i;
                    data_qn[1] <= data_qn[0];
                    data_qn[2] <= data_qn[1];
                    data_qn[3] <= data_d_i;
                end
            endcase
        end else begin
            data_qn <= data_qn;
        end
    end

    assign data_q_o = data_qn[3];
endmodule

// supports up to step size 4 (4 lines delay)
module variable_line_delay #(
    MAX_TILE_WIDTH = 64,
    DATA_WIDTH = 48
) (
    input   wire                  clk_i,
    input   wire                  new_tile_i,
    input   wire            [1:0] step_size_i,
    input   wire                  data_v_i,
    input   wire [DATA_WIDTH-1:0] data_d_i,
    output logic [DATA_WIDTH-1:0] data_q_o
);
    localparam ADDR_WIDTH = $clog2(MAX_TILE_WIDTH) + 2;

    logic [DATA_WIDTH-1:0] mem [(1 << ADDR_WIDTH)-1:0];
    logic [ADDR_WIDTH-1:0] write_ptr_q, write_ptr_d, read_ptr_q, read_ptr_d;

    logic read_v_q, read_v_d;

    always @(posedge clk_i) begin
        if (new_tile_i) begin
            write_ptr_q <= '0;
            read_ptr_q  <= '0;
            read_v_q    <= '0;
        end else begin
            write_ptr_q <= write_ptr_d;
            read_ptr_q  <= read_ptr_d;
            read_v_q    <= read_v_d;
        end

        if (data_v_i) begin
            mem[write_ptr_q] <= data_d_i;
            data_q_o[46:0] <= mem[read_ptr_q][46:0];
            data_q_o[47] <= mem[read_ptr_q][47] && read_v_q;
        end

    end

    logic [ADDR_WIDTH-1:0] delay_amt;
    always_comb begin
        write_ptr_d = data_v_i ? (write_ptr_q + ADDR_WIDTH'(1)) : write_ptr_q;
        read_ptr_d = (data_v_i && read_v_q) ? (read_ptr_q + ADDR_WIDTH'(1)) : read_ptr_q;

        case (step_size_i)
            2'b11: delay_amt = MAX_TILE_WIDTH * 4 - 9;
            2'b01: delay_amt = (MAX_TILE_WIDTH - 8) * 2 - 5;
            default: delay_amt = (MAX_TILE_WIDTH - 12) - 3;
        endcase

        read_v_d = (write_ptr_d - read_ptr_d == delay_amt);
    end
endmodule
/* verilator lint_on DECLFILENAME */
`default_nettype wire
