module tm_choice (
        input wire [7:0] d, //data byte in
        output logic [8:0] q_m //transition minimized output
    );
  always_comb begin
    logic [3:0] c;
    c = 0;
    for (int i = 0; i < 8; ++i) c += d[i];
    if (c > 4 || (c == 4 && d[0] == 0)) begin
        q_m[0] = d[0];
        q_m[8] = 1'b0;
        for (int i = 1; i < 8; ++i) begin
            q_m[i] = ~(q_m[i - 1] ^ d[i]);
        end
    end else begin
        q_m[0] = d[0];
        q_m[8] = 1'b1;
        for (int i = 1; i < 8; ++i) begin
            q_m[i] = q_m[i - 1] ^ d[i];
        end
    end
  end
endmodule