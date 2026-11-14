module interpolator #(
    parameter int WIDTH  = 320,
    parameter int HEIGHT = 180,
    parameter int STEPS  = 128
)(
    input  wire         clk,
    input  wire         rst,
    input  wire         start_anim,
    input  wire         start_frame,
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
    assign ready = !valid_3 || !full;
    assign rd_en = !empty && ready;
    assign wr_en = valid_3 && !full;
    
    // 1. get src pixel:
    logic [S_W:0] frame;
    evt_counter #(.MAX_COUNT(STEPS), .WIDTH(S_W + 1)) frame_counter (
        .clk(clk),
        .rst(rst || start_anim),
        .evt(start_frame && (frame != STEPS)),
        .count(frame));
    assign last_frame = (frame == STEPS);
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
    logic [X_W + S_W:0] w_src_x, w_dest_x;
    logic [Y_W + S_W:0] w_src_y, w_dest_y;
    always_ff @(posedge clk) begin
        valid_2 <= (rst || start_frame) ? 0 : (ready ? valid_1 : valid_2);
        if (ready) begin
            w_src_x <= src_x * (STEPS - frame);
            w_src_y <= src_y * (STEPS - frame);
            w_dest_x <= dest_x * frame;
            w_dest_y <= dest_y * frame;
        end
    end
    logic [X_W + S_W + 1:0] sum_x;
    logic [Y_W + S_W + 1:0] sum_y;
    assign sum_x = w_src_x + w_dest_x;
    assign sum_y = w_src_y + w_dest_y;

    // 3. output
    always_ff @(posedge clk) begin
        valid_3 <= (rst || start_frame) ? 0 : (ready ? valid_2 : valid_3);
        if (ready) begin
            d_in[30:15] <= ({7'b0, sum_x} << 7) >> S_W;
            d_in[14:0] <= ({7'b0, sum_y} << 7) >> S_W;
        end
    end

endmodule