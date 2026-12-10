/* Patrick Chu (p96chu)

Configurable stencil to take in seed (valid, ID, X, Y) one by one in raster order,
exposes relevant 9 candidates for comparison.

Takes in tile offsets from jfa_control, calculates center_x,y, candidates_v by internal counter.

Supports step sizes 4, 2, 1
*/

`timescale 1ns / 1ps
`default_nettype none

module jfa_stencil #(
    MAX_TILE_WIDTH = 64,
    DATA_WIDTH     = 48
) (
    input   wire                  clk_i,

    input   wire                  new_pass_i,               // must be asserted at least 1 cycle before seed_data_v
    input   wire           [10:0] offset_x_i,               // read on new_pass_i. Top left corner of final tile.
    input   wire            [9:0] offset_y_i,               // read on new_pass_i. Top left corner of final tile.
    input   wire            [1:0] step_size_i,              // read on new_pass_i. 3, 1, 0.
    input   wire                  seed_data_v_i,
    input   wire [DATA_WIDTH-1:0] seed_data_i,

    output logic signed    [11:0] center_x_o,               // global coordinate of center candidate
    output logic signed    [10:0] center_y_o,               // global coordinate of center candidate
    output logic                  candidates_v_o,           // candidate inside next pass?
    output logic [DATA_WIDTH-1:0] candidates_o [8:0]
);

    logic [10:0] offset_x_q;
    logic  [9:0] offset_y_q;
    logic  [1:0] step_size_q;
    logic signed [6:0] local_center_x_q, local_center_x_d, local_center_y_q, local_center_y_d; // relative to same cell that offset_x,y references

    logic [1:0] step_size_d;
    logic [2:0] margin_size;
    logic [6:0] local_rst_value;
    logic signed [6:0] next_tile_min, next_tile_max; // (inclusive, exclusive)
    always_comb begin
        step_size_d = new_pass_i ? step_size_i : step_size_q;
        margin_size = (step_size_q == 2'b11) ? 3'd7 : ((step_size_q == 2'b01) ? 3'd3 : 3'd1);
        local_rst_value = (step_size_d == 2'b11) ? 7'(-11) : ((step_size_d == 2'b01) ? 7'(-5) : 7'(-2));
        next_tile_min = (step_size_q == 2'b11) ? 7'(-3) : ((step_size_q == 2'b01) ? 7'(-1) : 7'(0));
        next_tile_max = (step_size_q == 2'b11) ? 7'(53) : ((step_size_q == 2'b01) ? 7'(51) : 7'(50));

        local_center_x_d = local_center_x_q;
        local_center_y_d = local_center_y_q;

        if (new_pass_i) begin
            local_center_x_d = local_rst_value;
            local_center_y_d = local_rst_value;
        end else if (seed_data_v_i) begin
            if (local_center_x_q == 7'(MAX_TILE_WIDTH - 15) + 7'(step_size_q)) begin
                local_center_x_d = local_rst_value;
                local_center_y_d = local_center_y_q + 1;
            end else begin
                local_center_x_d = local_center_x_q + 1;
            end
        end
    end

    always_ff @(posedge clk_i) begin
        if (new_pass_i) begin
            offset_x_q  <= offset_x_i;
            offset_y_q  <= offset_y_i;
        end
        step_size_q <= step_size_q;

        local_center_x_q <= local_center_x_d;
        local_center_y_q <= local_center_y_d;

        candidates_v_o  <= seed_data_v_i &&
                            (local_center_x_q >= next_tile_min && local_center_x_q < next_tile_max) &&
                            (local_center_y_q >= next_tile_min && local_center_y_q < next_tile_max);

        center_x_o      <= $signed({1'b0, offset_x_q}) + 12'(local_center_x_q);
        center_y_o      <= $signed({1'b0, offset_y_q}) + 11'(local_center_y_q);

        candidates_o[0] <= seed_data_v_i ? seed_data_i : candidates_o[0];
    end

    variable_shift_delay #(
        .DATA_WIDTH(DATA_WIDTH)
    ) vsd_2_1 (
        .clk_i,
        .step_size_i(step_size_q),
        .data_v_i(seed_data_v_i),
        .data_d_i(candidates_o[0]),
        .data_q_o(candidates_o[1])
    );

    variable_shift_delay #(
        .DATA_WIDTH(DATA_WIDTH)
    ) vsd_2_0 (
        .clk_i,
        .step_size_i(step_size_q),
        .data_v_i(seed_data_v_i),
        .data_d_i(candidates_o[1]),
        .data_q_o(candidates_o[2])
    );

    variable_line_delay #(
        .MAX_TILE_WIDTH(MAX_TILE_WIDTH),
        .DATA_WIDTH(DATA_WIDTH)
    ) vld_1 (
        .clk_i,
        .new_pass_i,
        .step_size_i(step_size_q),
        .data_v_i(seed_data_v_i),
        .data_d_i(candidates_o[2]),
        .data_q_o(candidates_o[3])
    );

    variable_shift_delay #(
        .DATA_WIDTH(DATA_WIDTH)
    ) vsd_1_1 (
        .clk_i,
        .step_size_i(step_size_q),
        .data_v_i(seed_data_v_i),
        .data_d_i(candidates_o[3]),
        .data_q_o(candidates_o[4])
    );


    variable_shift_delay #(
        .DATA_WIDTH(DATA_WIDTH)
    ) vsd_1_0 (
        .clk_i,
        .step_size_i(step_size_q),
        .data_v_i(seed_data_v_i),
        .data_d_i(candidates_o[4]),
        .data_q_o(candidates_o[5])
    );

    variable_line_delay #(
        .MAX_TILE_WIDTH(MAX_TILE_WIDTH),
        .DATA_WIDTH(DATA_WIDTH)
    ) vld_0 (
        .clk_i,
        .new_pass_i,
        .step_size_i(step_size_q),
        .data_v_i(seed_data_v_i),
        .data_d_i(candidates_o[5]),
        .data_q_o(candidates_o[6])
    );

    variable_shift_delay #(
        .DATA_WIDTH(DATA_WIDTH)
    ) vsd_0_1 (
        .clk_i,
        .step_size_i(step_size_q),
        .data_v_i(seed_data_v_i),
        .data_d_i(candidates_o[6]),
        .data_q_o(candidates_o[7])
    );


    variable_shift_delay #(
        .DATA_WIDTH(DATA_WIDTH)
    ) vsd_0_0 (
        .clk_i,
        .step_size_i(step_size_q),
        .data_v_i(seed_data_v_i),
        .data_d_i(candidates_o[7]),
        .data_q_o(candidates_o[8])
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
    input   wire                  new_pass_i,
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
        if (new_pass_i) begin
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
