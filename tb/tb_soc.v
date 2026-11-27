`timescale 1ns / 1ps

module tb_soc;
    reg  clk_50m = 1'b0;
    reg  rst_n   = 1'b0;
    reg  uart_rx = 1'b1;
    wire uart_tx;
    wire [2:0] led;

    wire       eth_txc, eth_tx_ctl, eth_rst_n, eth_mdc;
    wire [3:0] eth_txd;
    tri        eth_mdio;
    tri        usb_dp, usb_dm;
    wire       usb_pullup;

    always #10 clk_50m = ~clk_50m;

    soc_top #(
        .CLK_FREQ  (50_000_000),
        .BAUD_RATE (115200),
        .INIT_FILE ("fw/firmware.hex")
    ) dut (
        .clk_50m    (clk_50m),
        .rst_n      (rst_n),
        .uart_rx    (uart_rx),
        .uart_tx    (uart_tx),
        .led        (led),
        .eth_txc    (eth_txc),
        .eth_tx_ctl (eth_tx_ctl),
        .eth_txd    (eth_txd),
        .eth_rxc    (eth_txc),
        .eth_rx_ctl (eth_tx_ctl),
        .eth_rxd    (eth_txd),
        .eth_rst_n  (eth_rst_n),
        .eth_mdc    (eth_mdc),
        .eth_mdio   (eth_mdio),
        .usb_dp     (usb_dp),
        .usb_dm     (usb_dm),
        .usb_pullup (usb_pullup)
    );

    localparam integer BIT_NS = 1_000_000_000 / 115200;
    reg [7:0] rx_byte;
    integer b;

    initial begin
        #200;
        rst_n = 1'b1;
        #2_500_000;
        $display("\n[TB] LED=0x%h, DDR3_calib=%b, USB_pullup=%b, simulation finished.", led, dut.ddr3_calib_done, usb_pullup);
        $finish;
    end

    always @(negedge uart_tx) begin
        if (rst_n) begin
            #(BIT_NS + BIT_NS / 2);
            for (b = 0; b < 8; b = b + 1) begin
                rx_byte[b] = uart_tx;
                #(BIT_NS);
            end
            $write("%c", rx_byte);
        end
    end
endmodule
