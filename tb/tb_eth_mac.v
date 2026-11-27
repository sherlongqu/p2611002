// Standalone RGMII Loopback Testbench for eth_mac + eth_rgmii_if + eth_crc32
`timescale 1ns / 1ps

module tb_eth_mac;
    reg clk_sys     = 1'b0;
    reg clk_125m    = 1'b0;
    reg clk_125m_90 = 1'b0;
    reg rst_n       = 1'b0;

    always #10 clk_sys = ~clk_sys;
    always #4  clk_125m = ~clk_125m;
    always @(posedge clk_125m or negedge clk_125m) #2 clk_125m_90 <= clk_125m;

    reg         mmio_req = 1'b0;
    reg  [11:0] mmio_addr = 12'd0;
    reg  [31:0] mmio_wdata = 32'd0;
    reg  [3:0]  mmio_wstrb = 4'd0;
    wire [31:0] mmio_rdata;
    wire        mmio_ready;

    wire        gmii_tx_en, gmii_rx_clk, gmii_rx_dv;
    wire [7:0]  gmii_txd, gmii_rxd;
    wire        rgmii_txc, rgmii_tx_ctl, eth_rst_n, eth_mdc;
    wire [3:0]  rgmii_txd;
    tri         eth_mdio;

    eth_rgmii_if u_if (
        .clk_125m     (clk_125m),
        .clk_125m_90  (clk_125m_90),
        .gmii_tx_en   (gmii_tx_en),
        .gmii_txd     (gmii_txd),
        .gmii_rx_clk  (gmii_rx_clk),
        .gmii_rx_dv   (gmii_rx_dv),
        .gmii_rxd     (gmii_rxd),
        .rgmii_txc    (rgmii_txc),
        .rgmii_tx_ctl (rgmii_tx_ctl),
        .rgmii_txd    (rgmii_txd),
        .rgmii_rxc    (rgmii_txc),
        .rgmii_rx_ctl (rgmii_tx_ctl),
        .rgmii_rxd    (rgmii_txd)
    );

    eth_mac u_mac (
        .clk_sys     (clk_sys),
        .rst_sys_n   (rst_n),
        .clk_125m    (clk_125m),
        .mmio_req    (mmio_req),
        .mmio_addr   (mmio_addr),
        .mmio_wdata  (mmio_wdata),
        .mmio_wstrb  (mmio_wstrb),
        .mmio_rdata  (mmio_rdata),
        .mmio_ready  (mmio_ready),
        .gmii_tx_en  (gmii_tx_en),
        .gmii_txd    (gmii_txd),
        .gmii_rx_clk (gmii_rx_clk),
        .gmii_rx_dv  (gmii_rx_dv),
        .gmii_rxd    (gmii_rxd),
        .eth_rst_n   (eth_rst_n),
        .eth_mdc     (eth_mdc),
        .eth_mdio    (eth_mdio)
    );

    task mmio_write(input [11:0] addr, input [31:0] data);
        begin
            @(posedge clk_sys);
            mmio_req   <= 1'b1;
            mmio_addr  <= addr;
            mmio_wdata <= data;
            mmio_wstrb <= 4'hF;
            @(posedge clk_sys);
            while (!mmio_ready) @(posedge clk_sys);
            mmio_req   <= 1'b0;
            mmio_wstrb <= 4'h0;
        end
    endtask

    task mmio_read(input [11:0] addr, output [31:0] data);
        begin
            @(posedge clk_sys);
            mmio_req   <= 1'b1;
            mmio_addr  <= addr;
            mmio_wstrb <= 4'h0;
            @(posedge clk_sys);
            while (!mmio_ready) @(posedge clk_sys);
            data = mmio_rdata;
            mmio_req <= 1'b0;
        end
    endtask

    reg [31:0] st, rxlen, w0;
    integer i;

    initial begin
        #100;
        rst_n = 1'b1;
        #100;

        for (i = 0; i < 15; i = i + 1)
            mmio_write(12'h800 + (i * 4), 32'hAABB_CC00 + i);

        mmio_write(12'h008, 32'd60); // ETH_TX_LEN = 60
        mmio_write(12'h000, 32'd5);  // tx_start=1, phy_rst_n=1

        st = 0;
        repeat (500) begin
            mmio_read(12'h004, st);
            if (st[1]) begin
                mmio_read(12'h00C, rxlen);
                mmio_read(12'h800, w0);
                $display("[ETH_TB] RX ready! len=%0d, crc_err=%b, word0=0x%08x", rxlen, st[2], w0);
                $finish;
            end
        end
        $display("[ETH_TB] TIMEOUT waiting for RX frame!");
        $finish;
    end
endmodule
