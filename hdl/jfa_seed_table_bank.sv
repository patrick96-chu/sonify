/* Patrick Chu (p96chu)

Single bank mapping seedID[15:0] to {RGB[71:48], valid[47], Y[46:32], X[31:16], seedID[15:0]}.
Inter-bank comparison done in jfa_seed_table (top)
Resets upon new tile.
Lookup guaranteed 2 cycle latency. Invalid dout on missing seed.
*/

`timescale 1ns / 1ps
`default_nettype none

module jfa_seed_table_bank #(
    SETS       = 512
) (
    input   wire        clk_i,
    input   wire        rst_i,

    output logic        rst_done_o,

    input   wire [15:0] addra_i,
    input   wire        wea_i,
    input   wire [54:0] dina_i,         // {RGB[54:31], Y[30:16], X[15:0]}

    input   wire [15:0] addrb_i,
    output logic [71:0] doutb_o         // {RGB[71:48], valid[47], Y[46:32], X[31:16], seedID[15:0]}
);

    localparam LOG_SETS = $clog2(SETS);

    logic                rst_ing_q;
    logic [LOG_SETS-1:0] rst_addr_q;

    logic [LOG_SETS-1:0] hash_addra, hash_addrb;

    logic [LOG_SETS-1:0] mem_addra;
    logic                mem_wea;
    logic         [71:0] mem_dina;
    logic         [71:0] mem [SETS-1:0];
    logic         [71:0] doutb_q;
    always_ff @(posedge clk_i) begin
        if (mem_wea) begin
            mem[mem_addra] <= mem_dina;
        end

        doutb_q <= mem[hash_addrb];
        doutb_o <= doutb_q;
    end

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            rst_ing_q  <= 1'b1;
            rst_addr_q <= LOG_SETS'(SETS - 1);
        end else if (rst_ing_q) begin
            rst_addr_q <= rst_addr_q - LOG_SETS'(1);
            if (rst_addr_q == '0) rst_ing_q <= '0;
        end
    end

    always_comb begin
        hash_addra = addra_i[LOG_SETS-1:0] ^ LOG_SETS'(addra_i[15:LOG_SETS]);
        hash_addrb = addrb_i[LOG_SETS-1:0] ^ LOG_SETS'(addrb_i[15:LOG_SETS]);

        mem_addra  = rst_ing_q ? rst_addr_q : hash_addra;
        mem_wea    = rst_ing_q ? 1'b1       : wea_i;
        mem_dina   = rst_ing_q ? '0         : {dina_i[54:31], 1'b1, dina_i[30:0], addra_i};

        rst_done_o = !rst_ing_q && !(rst_i);
    end
endmodule

`default_nettype wire
