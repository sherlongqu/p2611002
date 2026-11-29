// Clock & Reset Generator for XC7K325T (50 MHz G22 input)
// Generates:
//   clk_sys     : 50 MHz system clock
//   clk_48m     : 48 MHz USB Full-Speed (12 Mbps, 4x oversample) clock
//   clk_125m    : 125 MHz RGMII TX clock
//   clk_125m_90 : 125 MHz 90-degree shifted RGMII TXC clock
//   clk_200m    : 200 MHz reference clock for DDR3 MIG sys_clk_i
`timescale 1ns / 1ps

module clk_gen (
    input  wire clk_50m,
    input  wire rst_n,
    output wire clk_sys,
    output wire clk_48m,
    output wire clk_125m,
    output wire clk_125m_90,
    output wire clk_200m,
    output wire clk_500m,   // MIG sys_clk (this MIG is built for 500 MHz)
    output wire locked
);

`ifdef SIMULATION
    reg r_48m     = 1'b0;
    reg r_125m    = 1'b0;
    reg r_125m_90 = 1'b0;
    reg r_200m    = 1'b0;
    reg r_500m    = 1'b0;
    always #10.417 r_48m     = ~r_48m;
    always #4      r_125m    = ~r_125m;
    always @(posedge r_125m or negedge r_125m) #2 r_125m_90 <= r_125m;
    always #2.5    r_200m    = ~r_200m;
    always #1      r_500m    = ~r_500m;

    assign clk_sys     = clk_50m;
    assign clk_48m     = r_48m;
    assign clk_125m    = r_125m;
    assign clk_125m_90 = r_125m_90;
    assign clk_200m    = r_200m;
    assign clk_500m    = r_500m;
    assign locked      = rst_n;
`else
    wire clk_fb_mmcm, clk_fb_pll;
    wire clk_50m_unbuf, clk_125m_unbuf, clk_125m_90_unbuf, clk_200m_unbuf, clk_500m_unbuf, clk_48m_unbuf;
    wire mmcm_locked, pll_locked;

    // MMCM: VCO = 50 MHz * 20 = 1000 MHz
    MMCME2_ADV #(
        .BANDWIDTH            ("OPTIMIZED"),
        .CLKFBOUT_MULT_F      (20.0),
        .CLKIN1_PERIOD        (20.0),
        .CLKOUT0_DIVIDE_F     (20.0), // 50 MHz
        .CLKOUT1_DIVIDE       (8),    // 125 MHz
        .CLKOUT1_PHASE        (0.0),
        .CLKOUT2_DIVIDE       (8),    // 125 MHz @ 90 deg
        .CLKOUT2_PHASE        (90.0),
        .CLKOUT3_DIVIDE       (5),    // 200 MHz
        .CLKOUT4_DIVIDE       (2),    // 500 MHz -> MIG sys_clk
        .DIVCLK_DIVIDE        (1)
    ) u_mmcm (
        .CLKIN1   (clk_50m),
        .CLKIN2   (1'b0),
        .CLKINSEL (1'b1),
        .CLKFBIN  (clk_fb_mmcm),
        .CLKFBOUT (clk_fb_mmcm),
        .CLKOUT0  (clk_50m_unbuf),
        .CLKOUT1  (clk_125m_unbuf),
        .CLKOUT2  (clk_125m_90_unbuf),
        .CLKOUT3  (clk_200m_unbuf),
        .CLKOUT4  (clk_500m_unbuf),
        .LOCKED   (mmcm_locked),
        .PWRDWN   (1'b0),
        .RST      (~rst_n),
        .DADDR    (7'd0),
        .DCLK     (1'b0),
        .DEN      (1'b0),
        .DI       (16'd0),
        .DWE      (1'b0),
        .PSCLK    (1'b0),
        .PSEN     (1'b0),
        .PSINCDEC (1'b0)
    );

    // PLL: VCO = 50 MHz * 24 = 1200 MHz -> 1200 / 25 = 48.000 MHz
    PLLE2_ADV #(
        .BANDWIDTH          ("OPTIMIZED"),
        .CLKFBOUT_MULT      (24),
        .CLKIN1_PERIOD      (20.0),
        .CLKOUT0_DIVIDE     (25), // 48 MHz
        .DIVCLK_DIVIDE      (1)
    ) u_pll_usb (
        .CLKIN1   (clk_50m),
        .CLKIN2   (1'b0),
        .CLKINSEL (1'b1),
        .CLKFBIN  (clk_fb_pll),
        .CLKFBOUT (clk_fb_pll),
        .CLKOUT0  (clk_48m_unbuf),
        .LOCKED   (pll_locked),
        .PWRDWN   (1'b0),
        .RST      (~rst_n),
        .DADDR    (7'd0),
        .DCLK     (1'b0),
        .DEN      (1'b0),
        .DI       (16'd0),
        .DWE      (1'b0)
    );

    BUFG u_bufg_sys     (.I(clk_50m_unbuf),     .O(clk_sys));
    BUFG u_bufg_48m     (.I(clk_48m_unbuf),     .O(clk_48m));
    BUFG u_bufg_125m    (.I(clk_125m_unbuf),    .O(clk_125m));
    BUFG u_bufg_125m_90 (.I(clk_125m_90_unbuf), .O(clk_125m_90));
    BUFG u_bufg_200m    (.I(clk_200m_unbuf),    .O(clk_200m));
    BUFG u_bufg_500m    (.I(clk_500m_unbuf),    .O(clk_500m));

    assign locked = mmcm_locked && pll_locked;
`endif

endmodule
