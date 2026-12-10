module uart_image_input #(
    parameter int INPUT_CLOCK_FREQ = 200_000_000,
    parameter int BAUD = 921600,
    parameter int NUM_PIXELS = 320 * 180
)(
    input  wire         clk,
    input  wire         rst,
    input  wire         uart_din,
    output logic        uart_dout,
    output logic [39:0] d_in,
    output logic        wr_en,
    input  wire         full,
    output logic        image_done
);
    localparam int CLKS_PER_BIT = INPUT_CLOCK_FREQ / BAUD;
    localparam logic [7:0] SYNC_1 = 8'h55;
    localparam logic [7:0] SYNC_2 = 8'hAA;
    localparam logic [7:0] ACK = 8'h06;
    localparam logic [7:0] NAK = 8'h15;

    // UART receive and transmit, crc:
    logic [7:0] rx_byte;
    logic rx_valid;
    uart_receive #(.INPUT_CLOCK_FREQ(INPUT_CLOCK_FREQ), .BAUD_RATE(BAUD)) rx (
        .clk(clk),
        .rst(rst),
        .din(uart_din),
        .dout_valid(rx_valid),
        .dout(rx_byte));
    logic [7:0] tx_byte;
    logic tx_start, tx_busy;
    uart_transmit #(.INPUT_CLOCK_FREQ(INPUT_CLOCK_FREQ), .BAUD_RATE(BAUD)) tx (
        .clk(clk),
        .rst(rst),
        .din(tx_byte),
        .trigger(tx_start),
        .busy(tx_busy),
        .dout(uart_dout));
    function automatic logic [31:0] crc32(input logic [31:0] crc, input logic [7:0] b);
        logic [31:0] c;
        c = crc ^ {24'b0, b};
        for (int i = 0; i < 8; i++)
            c = c[0] ? ((c >> 1) ^ 32'hEDB88320) : (c >> 1);
        return c;
    endfunction

    // FSM:
    typedef enum logic [3:0] {SYNC, HEADER, DATA, CRC, CHECK, WRITE, SEND_ACK, SEND_NAK} state_t;
    state_t state;
    // sync:
    logic start;
    // header:
    logic [15:0] packet_num;
    logic [15:0] length;
    logic [15:0] last_byte;
    logic length_ok;
    // data:
    logic [15:0] byte_idx;
    logic [1:0] hdr_idx;
    logic [8:0] pix_idx;
    logic [1:0] rgb_idx;
    logic [15:0] rg;
    logic [23:0] pixels [256];
    // crc:
    logic [1:0] crc_idx;
    logic [31:0] crc, rx_crc;
    // write:
    logic [8:0] count;
    logic loaded;
    always_ff @(posedge clk) begin
        tx_start <= 0;
        image_done <= 0;
        if (rst) begin
            state <= SYNC;
            start <= 0;
        end else begin
            case (state)
                SYNC: if (rx_valid) begin
                    if (start && rx_byte == SYNC_2) begin
                        start <= 0;
                        state <= HEADER;
                        hdr_idx <= 0;
                        crc <= 32'hFFFFFFFF;
                    end else start <= (rx_byte == SYNC_1);
                end
                HEADER: if (rx_valid) begin
                    crc <= crc32(crc, rx_byte);
                    hdr_idx <= hdr_idx + 1;
                    if (hdr_idx == 0) begin
                        packet_num[15:8] <= rx_byte;
                    end else if (hdr_idx == 1) begin
                        packet_num[7:0] <= rx_byte;
                    end else if (hdr_idx == 2) begin
                        length[15:8] <= rx_byte;
                    end else if (hdr_idx == 3) begin
                        length[7:0] <= rx_byte;
                        last_byte <= {length[15:8], rx_byte} - 1;
                        length_ok <= {length[15:8], rx_byte} != 0 && {length[15:8], rx_byte} <= 768;
                        if ({length[15:8], rx_byte} == 0) state <= CRC;
                        else state <= DATA;
                        byte_idx <= 0;
                        pix_idx <= 0;
                        rgb_idx <= 0;
                        crc_idx <= 0;
                    end
                end
                DATA: if (rx_valid) begin
                    crc <= crc32(crc, rx_byte);
                    byte_idx <= byte_idx + 1;
                    rgb_idx <= (rgb_idx == 2 ? 0 : rgb_idx + 1);
                    if (rgb_idx == 0) rg[15:8] <= rx_byte;
                    else if (rgb_idx == 1) rg[7:0] <= rx_byte;
                    else begin
                        pixels[pix_idx[7:0]] <= {rg, rx_byte};
                        pix_idx <= pix_idx + 1;
                    end
                    if (byte_idx == last_byte) state <= CRC;
                end
                CRC: if (rx_valid) begin
                    rx_crc <= {rx_crc[23:0], rx_byte};
                    crc_idx <= crc_idx + 1;
                    if (crc_idx == 3) state <= CHECK;
                end
                CHECK: begin
                    count <= pix_idx;
                    pix_idx <= 0;
                    loaded <= 0;
                    if (~crc == rx_crc && length_ok && rgb_idx == 0
                            && (packet_num << 8) + pix_idx <= NUM_PIXELS) state <= WRITE;
                    else state <= SEND_NAK;
                end
                WRITE: if (!loaded) begin
                    d_in <= {16'(packet_num << 8) + 16'(pix_idx), pixels[pix_idx[7:0]]};
                    loaded <= 1;
                end else if (!full) begin
                    loaded <= 0;
                    pix_idx <= pix_idx + 1;
                    if (pix_idx == count - 1) begin
                        if ((packet_num << 8) + count == NUM_PIXELS) image_done <= 1;
                        state <= SEND_ACK;
                    end
                end
                SEND_ACK: if (!tx_busy) begin
                    tx_byte <= ACK;
                    tx_start <= 1;
                    state <= SYNC;
                end
                SEND_NAK: if (!tx_busy) begin
                    tx_byte <= NAK;
                    tx_start <= 1;
                    state <= SYNC;
                end
                default: state <= SYNC;
            endcase
        end
    end
    assign wr_en = (state == WRITE) && loaded && !full;
endmodule