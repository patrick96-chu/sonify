module nl_interpolator #(
    parameter int WIDTH  = 320,
    parameter int HEIGHT = 180,
    parameter int STEPS  = 128
)(
    input  wire         clk,
    input  wire         rst,
    input  wire         start_anim,
    input  wire         start_frame,
    input  wire         nonlinear,
    output logic        last_frame,

    input  wire  [15:0] d_out,
    input  wire         empty,
    output logic        rd_en,

    output logic [30:0] d_in,
    output logic        wr_en,
    input  wire         full
);
    localparam int X_W = $clog2(WIDTH);
    localparam int Y_W = $clog2(HEIGHT);
    localparam int S_W = $clog2(STEPS);
    localparam int DEST_SHIFT = 16 + X_W;
    localparam longint DEST_MULT = ((64'd1 << DEST_SHIFT) + WIDTH - 1) / WIDTH;

    // for whole module:
    logic ready;
    logic valid_1, valid_2, valid_3;
    logic [2:0] w_ready;
    assign ready = !valid_3 || !full;
    assign rd_en = !empty && ready && w_ready[2];
    assign wr_en = valid_3 && !full;
    
    // 1. get src pixel:
    logic [S_W:0] frame;
    evt_counter #(.MAX_COUNT(STEPS), .WIDTH(S_W + 1)) frame_counter (
        .clk(clk),
        .rst(rst || start_anim),
        .evt(start_frame && (frame != STEPS)),
        .count(frame));
    assign last_frame = (frame == STEPS);

    // 3t^2 - 2t^3 (smooth map from [0,1] to itself), with F fraction bits for accuracy
    localparam int F = (2 * S_W < 6) ? 2 * S_W : 6; // make sure works for smaller step, shift can't be negative
    logic [2 * S_W:0] frame_sq;
    logic [S_W + 1:0] frame_fac;
    logic [3 * S_W:0] frame_cube;
    logic [S_W + F:0] weight;
    logic nonlinear_q; // only changes between frames
    always_ff @(posedge clk) begin
        w_ready <= (rst || start_anim || start_frame) ? 0 : {w_ready[1:0], 1'b1};
        if (rst || start_anim || start_frame) nonlinear_q <= nonlinear;
        frame_sq <= frame * frame;
        frame_fac <= 3 * STEPS - 2 * frame;
        frame_cube <= frame_sq * frame_fac;
        if (nonlinear_q) weight <= (frame_cube + ((STEPS * STEPS) >> (F + 1))) >> (2 * S_W - F);
        else weight <= frame << F;
    end
    logic [X_W - 1:0] col;
    logic [Y_W - 1:0] row;
    evt_counter #(.MAX_COUNT(WIDTH - 1), .WIDTH(X_W)) col_counter (
        .clk(clk),
        .rst(rst || start_frame),
        .evt(rd_en),
        .count(col));
    evt_counter #(.MAX_COUNT(HEIGHT - 1), .WIDTH(Y_W)) row_counter (
        .clk(clk),
        .rst(rst || start_frame),
        .evt(rd_en && (col == WIDTH - 1)),
        .count(row));
    logic [15:0] dest;
    logic [X_W - 1:0] src_x;
    logic [Y_W - 1:0] src_y;
    always_ff @(posedge clk) begin
        valid_1 <= (rst || start_frame) ? 0 : (ready ? rd_en : valid_1);
        if (ready) begin
            dest <= d_out;
            src_x <= col;
            src_y <= row;
        end
    end
    logic [X_W - 1:0] dest_x;
    logic [Y_W - 1:0] dest_y;
    assign dest_y = (dest * DEST_MULT) >> DEST_SHIFT;
    assign dest_x = dest - dest_y * WIDTH;

    // 2. weighted sums
    logic [X_W + S_W + F:0] w_src_x, w_dest_x;
    logic [Y_W + S_W + F:0] w_src_y, w_dest_y;
    always_ff @(posedge clk) begin
        valid_2 <= (rst || start_frame) ? 0 : (ready ? valid_1 : valid_2);
        if (ready) begin
            w_src_x <= src_x * ((STEPS << F) - weight);
            w_src_y <= src_y * ((STEPS << F) - weight);
            w_dest_x <= dest_x * weight;
            w_dest_y <= dest_y * weight;
        end
    end
    logic [X_W + S_W + F + 1:0] sum_x;
    logic [Y_W + S_W + F + 1:0] sum_y;
    assign sum_x = w_src_x + w_dest_x;
    assign sum_y = w_src_y + w_dest_y;

    // 3. output
    always_ff @(posedge clk) begin
        valid_3 <= (rst || start_frame) ? 0 : (ready ? valid_2 : valid_3);
        if (ready) begin
            d_in[30:16] <= ({7'b0, sum_y} << 7) >> (S_W + F);
            d_in[15:0] <= ({7'b0, sum_x} << 7) >> (S_W + F);
        end
    end

endmodule
