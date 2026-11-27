// IEEE 802.3 Ethernet CRC-32 (LSB-first, reflected polynomial 0xEDB88320)
`timescale 1ns / 1ps

module eth_crc32 (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        crc_init,
    input  wire        crc_en,
    input  wire [7:0]  data_in,
    output reg  [31:0] crc_reg,
    output wire [31:0] crc_fcs
);

    function [31:0] next_crc32;
        input [31:0] crc;
        input [7:0]  d;
        integer i;
        reg [31:0] c;
        begin
            c = crc ^ {24'd0, d};
            for (i = 0; i < 8; i = i + 1) begin
                if (c[0])
                    c = (c >> 1) ^ 32'hEDB88320;
                else
                    c = (c >> 1);
            end
            next_crc32 = c;
        end
    endfunction

    assign crc_fcs = ~crc_reg;

    always @(posedge clk) begin
        if (!rst_n) begin
            crc_reg <= 32'hFFFF_FFFF;
        end else if (crc_init) begin
            crc_reg <= 32'hFFFF_FFFF;
        end else if (crc_en) begin
            crc_reg <= next_crc32(crc_reg, data_in);
        end
    end

endmodule
