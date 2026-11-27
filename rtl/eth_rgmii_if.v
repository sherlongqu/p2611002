// RGMII <-> GMII Physical Interface Adapter (Kintex-7 IDDR/ODDR)
`timescale 1ns / 1ps

module eth_rgmii_if (
    input  wire       clk_125m,
    input  wire       clk_125m_90,

    // GMII TX (clk_125m domain)
    input  wire       gmii_tx_en,
    input  wire [7:0] gmii_txd,

    // GMII RX (rgmii_rxc domain)
    output wire       gmii_rx_clk,
    output wire       gmii_rx_dv,
    output wire [7:0] gmii_rxd,

    // RGMII PHY pins
    output wire       rgmii_txc,
    output wire       rgmii_tx_ctl,
    output wire [3:0] rgmii_txd,
    input  wire       rgmii_rxc,
    input  wire       rgmii_rx_ctl,
    input  wire [3:0] rgmii_rxd
);

`ifdef SIMULATION
    assign rgmii_txc    = clk_125m_90;
    assign rgmii_tx_ctl = clk_125m ? gmii_tx_en : gmii_tx_en;
    assign rgmii_txd    = clk_125m ? gmii_txd[3:0] : gmii_txd[7:4];

    reg [3:0] rx_lo;
    reg       rx_dv_lo;
    reg [7:0] rx_byte;
    reg       rx_dv_reg;

    assign gmii_rx_clk = rgmii_rxc;
    assign gmii_rx_dv  = rx_dv_reg;
    assign gmii_rxd    = rx_byte;

    always @(posedge rgmii_rxc) begin
        rx_lo    <= rgmii_rxd;
        rx_dv_lo <= rgmii_rx_ctl;
    end
    always @(negedge rgmii_rxc) begin
        rx_byte   <= {rgmii_rxd, rx_lo};
        rx_dv_reg <= rx_dv_lo;
    end
`else
    wire rx_clk_buf;
    BUFG u_rgmii_rxc_bufg (.I(rgmii_rxc), .O(rx_clk_buf));
    assign gmii_rx_clk = rx_clk_buf;

    // RGMII TX Clock (90-degree shifted for center-aligned DDR)
    ODDR #(
        .DDR_CLK_EDGE ("SAME_EDGE"),
        .INIT         (1'b0),
        .SRTYPE       ("SYNC")
    ) u_oddr_txc (
        .Q  (rgmii_txc),
        .C  (clk_125m_90),
        .CE (1'b1),
        .D1 (1'b1),
        .D2 (1'b0),
        .R  (1'b0),
        .S  (1'b0)
    );

    // RGMII TX Control
    ODDR #(
        .DDR_CLK_EDGE ("SAME_EDGE"),
        .INIT         (1'b0),
        .SRTYPE       ("SYNC")
    ) u_oddr_tx_ctl (
        .Q  (rgmii_tx_ctl),
        .C  (clk_125m),
        .CE (1'b1),
        .D1 (gmii_tx_en),
        .D2 (gmii_tx_en),
        .R  (1'b0),
        .S  (1'b0)
    );

    // RGMII TX Data [3:0]
    genvar i;
    generate
        for (i = 0; i < 4; i = i + 1) begin : gen_txd
            ODDR #(
                .DDR_CLK_EDGE ("SAME_EDGE"),
                .INIT         (1'b0),
                .SRTYPE       ("SYNC")
            ) u_oddr_txd (
                .Q  (rgmii_txd[i]),
                .C  (clk_125m),
                .CE (1'b1),
                .D1 (gmii_txd[i]),
                .D2 (gmii_txd[i+4]),
                .R  (1'b0),
                .S  (1'b0)
            );
        end
    endgenerate

    // RGMII RX Control
    wire rx_ctl_hi_unused;
    IDDR #(
        .DDR_CLK_EDGE ("SAME_EDGE_PIPELINED"),
        .INIT_Q1      (1'b0),
        .INIT_Q2      (1'b0),
        .SRTYPE       ("SYNC")
    ) u_iddr_rx_ctl (
        .Q1 (gmii_rx_dv),
        .Q2 (rx_ctl_hi_unused),
        .C  (rx_clk_buf),
        .CE (1'b1),
        .D  (rgmii_rx_ctl),
        .R  (1'b0),
        .S  (1'b0)
    );

    // RGMII RX Data [3:0]
    generate
        for (i = 0; i < 4; i = i + 1) begin : gen_rxd
            IDDR #(
                .DDR_CLK_EDGE ("SAME_EDGE_PIPELINED"),
                .INIT_Q1      (1'b0),
                .INIT_Q2      (1'b0),
                .SRTYPE       ("SYNC")
            ) u_iddr_rxd (
                .Q1 (gmii_rxd[i]),
                .Q2 (gmii_rxd[i+4]),
                .C  (rx_clk_buf),
                .CE (1'b1),
                .D  (rgmii_rxd[i]),
                .R  (1'b0),
                .S  (1'b0)
            );
        end
    endgenerate
`endif

endmodule
