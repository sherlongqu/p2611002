// IEEE 802.3 Clause 22 MDIO Master Controller (MDC = CLK_FREQ / 20)
`timescale 1ns / 1ps

module eth_mdio #(
    parameter integer CLK_DIV = 10 // half-period in clk_sys cycles (50MHz / 20 = 2.5MHz MDC)
) (
    input  wire        clk,
    input  wire        rst_n,

    input  wire        start,
    input  wire        rw,       // 1 = read, 0 = write
    input  wire [4:0]  phy_addr,
    input  wire [4:0]  reg_addr,
    input  wire [15:0] wdata,
    output reg  [15:0] rdata,
    output reg         busy,

    output reg         mdc,
    inout  wire        mdio
);

    reg        mdio_out;
    reg        mdio_oe;
    assign mdio = mdio_oe ? mdio_out : 1'bz;

    reg [7:0]  div_cnt;
    reg [6:0]  bit_cnt; // 32 preamble + 32 frame = 64 bits
    reg [63:0] shift_tx;
    reg [15:0] shift_rx;
    reg        is_read;

    always @(posedge clk) begin
        if (!rst_n) begin
            busy     <= 1'b0;
            mdc      <= 1'b0;
            mdio_out <= 1'b1;
            mdio_oe  <= 1'b0;
            div_cnt  <= 8'd0;
            bit_cnt  <= 7'd0;
            rdata    <= 16'd0;
            shift_tx <= 64'hFFFF_FFFF_FFFF_FFFF;
            shift_rx <= 16'd0;
            is_read  <= 1'b0;
        end else if (!busy) begin
            mdc     <= 1'b0;
            mdio_oe <= 1'b0;
            if (start) begin
                busy     <= 1'b1;
                is_read  <= rw;
                div_cnt  <= 8'd0;
                bit_cnt  <= 7'd0;
                // 32x '1' preamble + ST(01) + OP(10=rd,01=wr) + PHY(5) + REG(5) + TA(10) + DATA(16)
                shift_tx <= {32'hFFFF_FFFF, 2'b01, (rw ? 2'b10 : 2'b01), phy_addr, reg_addr, 2'b10, (rw ? 16'hFFFF : wdata)};
            end
        end else begin
            if (div_cnt == CLK_DIV - 1) begin
                div_cnt <= 8'd0;
                mdc     <= ~mdc;

                if (!mdc) begin
                    // Rising edge of MDC: sample MDIO on read data phase (bits 48..63)
                    if (is_read && bit_cnt >= 7'd48 && bit_cnt < 7'd64)
                        shift_rx <= {shift_rx[14:0], mdio};
                end else begin
                    // Falling edge of MDC: advance bit & drive next MDIO
                    if (bit_cnt == 7'd63) begin
                        busy    <= 1'b0;
                        mdio_oe <= 1'b0;
                        if (is_read)
                            rdata <= shift_rx;
                    end else begin
                        bit_cnt  <= bit_cnt + 7'd1;
                        shift_tx <= {shift_tx[62:0], 1'b1};
                    end
                end
            end else begin
                div_cnt <= div_cnt + 8'd1;
            end

            // Drive MDIO except during turnaround/read data for read transactions
            if (is_read && bit_cnt >= 7'd46) begin
                mdio_oe <= 1'b0;
            end else begin
                mdio_oe  <= 1'b1;
                mdio_out <= shift_tx[63];
            end
        end
    end

endmodule
