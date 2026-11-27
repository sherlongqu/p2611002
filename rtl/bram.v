// Single-port synchronous Block RAM with byte write enables
`timescale 1ns / 1ps

module bram #(
    parameter integer WORDS     = 16384, // 64 KB
    parameter         INIT_FILE = "fw/firmware.hex"
) (
    input  wire        clk,
    input  wire        en,
    input  wire [3:0]  wstrb,
    input  wire [13:0] addr,
    input  wire [31:0] wdata,
    output reg  [31:0] rdata
);

    reg [31:0] mem [0:WORDS-1];

    initial begin
        if (INIT_FILE != "")
            $readmemh(INIT_FILE, mem);
    end

    always @(posedge clk) begin
        if (en) begin
            if (wstrb[0]) mem[addr][7:0]   <= wdata[7:0];
            if (wstrb[1]) mem[addr][15:8]  <= wdata[15:8];
            if (wstrb[2]) mem[addr][23:16] <= wdata[23:16];
            if (wstrb[3]) mem[addr][31:24] <= wdata[31:24];
            rdata <= mem[addr];
        end
    end

endmodule
