// Bring-up wrapper (no-MIG build): same ports as soc_top *without* the DDR3
// physical interface, which only exists when USE_MIG_IP is defined.
// Adds a free-running counter for the ILA; the debug core is inserted by
// scripts/build_ila.tcl via create_debug_core.
`timescale 1ns / 1ps

module soc_top_ila (
    input  wire        clk_50m,
    input  wire        rst_n,
    input  wire        uart_rx,
    output wire        uart_tx,
    output wire [2:0]  led,
    output wire        eth_txc,
    output wire        eth_tx_ctl,
    output wire [3:0]  eth_txd,
    input  wire        eth_rxc,
    input  wire        eth_rx_ctl,
    input  wire [3:0]  eth_rxd,
    output wire        eth_rst_n,
    output wire        eth_mdc,
    inout  wire        eth_mdio,
    inout  wire        usb_dp,
    inout  wire        usb_dm,
    output wire        usb_pullup
);

    (* keep = "true" *) reg [7:0] dbg_cnt = 8'd0;
    always @(posedge clk_50m or negedge rst_n) begin
        if (!rst_n) dbg_cnt <= 8'd0;
        else        dbg_cnt <= dbg_cnt + 8'd1;
    end

    soc_top u_soc (
        .clk_50m    (clk_50m),
        .rst_n      (rst_n),
        .uart_rx    (uart_rx),
        .uart_tx    (uart_tx),
        .led        (led),
        .eth_txc    (eth_txc),
        .eth_tx_ctl (eth_tx_ctl),
        .eth_txd    (eth_txd),
        .eth_rxc    (eth_rxc),
        .eth_rx_ctl (eth_rx_ctl),
        .eth_rxd    (eth_rxd),
        .eth_rst_n  (eth_rst_n),
        .eth_mdc    (eth_mdc),
        .eth_mdio   (eth_mdio),
        .usb_dp     (usb_dp),
        .usb_dm     (usb_dm),
        .usb_pullup (usb_pullup)
    );

endmodule
