// Top-level RV32I SoC with DDR3L (MIG 7-Series Native UI), Gigabit Ethernet (RGMII), & USB 1.1 FS
// Target: Xilinx Kintex-7 XC7K325T-2FFG676
//
// Memory Map:
//   0x0000_0000 - 0x0000_FFFF : 64 KB Block RAM (Boot Code & Stack)
//   0x1000_0000               : UART_DATA   (W: TX byte, R: [7:0] RX byte, [8] RX valid)
//   0x1000_0004               : UART_STATUS (R: [0] TX busy, [1] RX valid)
//   0x1000_0010               : GPIO_LED    (R/W: [2:0] Onboard LEDs B26/C26/D26)
//   0x1000_0020               : DDR3_STATUS (R: [0] init_calib_complete)
//   0x1000_1000 - 0x1000_1FFF : ETH_MAC     (Control, Status, MDIO, 2KB TX/RX Buffers)
//   0x1000_2000 - 0x1000_2FFF : USB_CTRL    (Control, Status, 256B TX/RX Buffers)
//   0x8000_0000 - 0xBFFF_FFFF : 1 GB DDR3L  (2x MT41K256M16TW-107:P via MIG)
`timescale 1ns / 1ps

module soc_top #(
    parameter integer CLK_FREQ  = 50_000_000,
    parameter integer BAUD_RATE = 115200,
    parameter         INIT_FILE = "fw/firmware.hex"
) (
    input  wire        clk_50m,
    input  wire        rst_n,

    // UART
    input  wire        uart_rx,
    output wire        uart_tx,

    // Onboard LEDs (B26, C26, D26)
    output reg  [2:0]  led,

    // Gigabit Ethernet RGMII PHY
    output wire        eth_txc,
    output wire        eth_tx_ctl,
    output wire [3:0]  eth_txd,
    input  wire        eth_rxc,
    input  wire        eth_rx_ctl,
    input  wire [3:0]  eth_rxd,
    output wire        eth_rst_n,
    output wire        eth_mdc,
    inout  wire        eth_mdio,

    // USB 1.1 Full-Speed Soft-PHY
    inout  wire        usb_dp,
    inout  wire        usb_dm,
    output wire        usb_pullup

`ifdef USE_MIG_IP
    ,
    // DDR3L Physical Interface (2x MT41K256M16TW-107:P)
    inout  wire [31:0] ddr3_dq,
    inout  wire [3:0]  ddr3_dqs_n,
    inout  wire [3:0]  ddr3_dqs_p,
    output wire [14:0] ddr3_addr,
    output wire [2:0]  ddr3_ba,
    output wire        ddr3_ras_n,
    output wire        ddr3_cas_n,
    output wire        ddr3_we_n,
    output wire        ddr3_reset_n,
    output wire [0:0]  ddr3_ck_p,
    output wire [0:0]  ddr3_ck_n,
    output wire [0:0]  ddr3_cke,
    output wire [0:0]  ddr3_cs_n,
    output wire [3:0]  ddr3_dm,
    output wire [0:0]  ddr3_odt
`endif
);

    wire clk_sys, clk_48m, clk_125m, clk_125m_90, clk_200m, clk_500m, pll_locked;
    clk_gen u_clk_gen (
        .clk_50m     (clk_50m),
        .rst_n       (rst_n),
        .clk_sys     (clk_sys),
        .clk_48m     (clk_48m),
        .clk_125m    (clk_125m),
        .clk_125m_90 (clk_125m_90),
        .clk_200m    (clk_200m),
        .clk_500m    (clk_500m),
        .locked      (pll_locked)
    );

    reg rst_sync1, rst_sync2;
    always @(posedge clk_sys or negedge rst_n) begin
        if (!rst_n) begin
            rst_sync1 <= 1'b0;
            rst_sync2 <= 1'b0;
        end else if (pll_locked) begin
            rst_sync1 <= 1'b1;
            rst_sync2 <= rst_sync1;
        end
    end
    wire sys_rst_n = rst_sync2;

    // CPU bus
    wire [31:0] mem_addr;
    wire [31:0] mem_wdata;
    wire [3:0]  mem_wstrb;
    wire        mem_rstrb;
    reg  [31:0] mem_rdata;
    reg         mem_ready;
    wire        cpu_trap;

    wire bus_req  = mem_rstrb || (|mem_wstrb);
    wire sel_bram = (mem_addr[31:16] == 16'h0000);
    wire sel_sys  = (mem_addr[31:12] == 20'h10000);
    wire sel_eth  = (mem_addr[31:12] == 20'h10001);
    wire sel_usb  = (mem_addr[31:12] == 20'h10002);
    wire sel_ddr3 = (mem_addr[31:30] == 2'b10);

    // -------------------------------------------------------------------------
    // 64 KB Boot/System BRAM
    // -------------------------------------------------------------------------
    wire [31:0] bram_rdata;
    reg         bram_ready;

    bram #(
        .WORDS     (16384),
        .INIT_FILE (INIT_FILE)
    ) u_bram (
        .clk   (clk_sys),
        .en    (sel_bram && bus_req && !bram_ready),
        .wstrb (sel_bram ? mem_wstrb : 4'b0000),
        .addr  (mem_addr[15:2]),
        .wdata (mem_wdata),
        .rdata (bram_rdata)
    );

    // -------------------------------------------------------------------------
    // UART & System MMIO
    // -------------------------------------------------------------------------
    reg        uart_tx_start;
    reg  [7:0] uart_tx_data;
    wire       uart_tx_busy;
    reg        uart_rx_clear;
    wire [7:0] uart_rx_data;
    wire       uart_rx_valid;

    uart_tx #(
        .CLK_FREQ  (CLK_FREQ),
        .BAUD_RATE (BAUD_RATE)
    ) u_uart_tx (
        .clk      (clk_sys),
        .rst_n    (sys_rst_n),
        .tx_start (uart_tx_start),
        .tx_data  (uart_tx_data),
        .tx       (uart_tx),
        .tx_busy  (uart_tx_busy)
    );

    uart_rx #(
        .CLK_FREQ  (CLK_FREQ),
        .BAUD_RATE (BAUD_RATE)
    ) u_uart_rx (
        .clk      (clk_sys),
        .rst_n    (sys_rst_n),
        .rx       (uart_rx),
        .rx_clear (uart_rx_clear),
        .rx_data  (uart_rx_data),
        .rx_valid (uart_rx_valid)
    );

    // ------------------------------------------- JTAG console (no pins needed)
    // Everything the CPU writes to UART_DATA is captured and read out over the
    // JTAG chain; bytes pushed from the host are presented through the same
    // receive path as the UART pins.  See rtl/jtag_uart.v.
    wire [7:0] jtag_rx_data;
    wire       jtag_rx_valid;
    reg        jtag_rx_clear;

    jtag_uart u_jtag_uart (
        .clk      (clk_sys),
        .rst_n    (sys_rst_n),
        .tx_start (uart_tx_start),
        .tx_data  (uart_tx_data),
        .rx_valid (jtag_rx_valid),
        .rx_data  (jtag_rx_data),
        .rx_clear (jtag_rx_clear)
    );

    wire ddr3_calib_done;
    reg  sys_ready;
    reg [31:0] sys_rdata;

    always @(posedge clk_sys) begin
        if (!sys_rst_n) begin
            bram_ready    <= 1'b0;
            sys_ready     <= 1'b0;
            sys_rdata     <= 32'd0;
            uart_tx_start <= 1'b0;
            uart_tx_data  <= 8'd0;
            uart_rx_clear <= 1'b0;
            led           <= 3'b001;
        end else begin
            uart_tx_start <= 1'b0;
            uart_rx_clear <= 1'b0;
            jtag_rx_clear <= 1'b0;
            bram_ready    <= sel_bram && bus_req && !bram_ready;

            if (sel_sys && bus_req && !sys_ready) begin
                sys_ready <= 1'b1;
                case (mem_addr[7:0])
                    8'h00: begin
                        if (|mem_wstrb) begin
                            uart_tx_data  <= mem_wdata[7:0];
                            uart_tx_start <= 1'b1;
                        end else begin
                            sys_rdata     <= {23'd0, (uart_rx_valid | jtag_rx_valid),
                                              jtag_rx_valid ? jtag_rx_data : uart_rx_data};
                            uart_rx_clear <= 1'b1;
                            jtag_rx_clear <= 1'b1;
                        end
                    end
                    8'h04: sys_rdata <= {30'd0, uart_rx_valid, uart_tx_busy};
                    8'h10: begin
                        if (|mem_wstrb)
                            led <= mem_wdata[2:0];
                        sys_rdata <= {29'd0, led};
                    end
                    8'h20: sys_rdata <= {31'd0, ddr3_calib_done};
                    default: sys_rdata <= 32'd0;
                endcase
            end else begin
                sys_ready <= 1'b0;
            end
        end
    end

`ifdef SOC_MIN
    // Bring-up build: the Ethernet MAC and USB controller are not needed to
    // prove the CPU + DDR3 + console path, and their RGMII clock tree on
    // unassigned connector pins makes place/route stall.  Park both buses.
    wire [31:0] eth_rdata;
    wire        eth_ready;
    wire [31:0] usb_rdata;
    wire        usb_ready;

    assign eth_rdata   = 32'd0;
    assign eth_ready   = 1'b0;
    assign eth_txc     = 1'b0;
    assign eth_tx_ctl  = 1'b0;
    assign eth_txd     = 4'd0;
    assign eth_rst_n   = 1'b1;
    assign eth_mdc     = 1'b0;
    assign eth_mdio    = 1'bz;

    assign usb_rdata   = 32'd0;
    assign usb_ready   = 1'b0;
    assign usb_dp      = 1'bz;
    assign usb_dm      = 1'bz;
    assign usb_pullup  = 1'b0;
`else
    // -------------------------------------------------------------------------
    // Gigabit Ethernet RGMII MAC
    // -------------------------------------------------------------------------
    wire        gmii_tx_en;
    wire [7:0]  gmii_txd;
    wire        gmii_rx_clk;
    wire        gmii_rx_dv;
    wire [7:0]  gmii_rxd;
    wire [31:0] eth_rdata;
    wire        eth_ready;

    eth_rgmii_if u_eth_rgmii (
        .clk_125m     (clk_125m),
        .clk_125m_90  (clk_125m_90),
        .gmii_tx_en   (gmii_tx_en),
        .gmii_txd     (gmii_txd),
        .gmii_rx_clk  (gmii_rx_clk),
        .gmii_rx_dv   (gmii_rx_dv),
        .gmii_rxd     (gmii_rxd),
        .rgmii_txc    (eth_txc),
        .rgmii_tx_ctl (eth_tx_ctl),
        .rgmii_txd    (eth_txd),
        .rgmii_rxc    (eth_rxc),
        .rgmii_rx_ctl (eth_rx_ctl),
        .rgmii_rxd    (eth_rxd)
    );

    eth_mac u_eth_mac (
        .clk_sys     (clk_sys),
        .rst_sys_n   (sys_rst_n),
        .clk_125m    (clk_125m),
        .mmio_req    (sel_eth && bus_req),
        .mmio_addr   (mem_addr[11:0]),
        .mmio_wdata  (mem_wdata),
        .mmio_wstrb  (mem_wstrb),
        .mmio_rdata  (eth_rdata),
        .mmio_ready  (eth_ready),
        .gmii_tx_en  (gmii_tx_en),
        .gmii_txd    (gmii_txd),
        .gmii_rx_clk (gmii_rx_clk),
        .gmii_rx_dv  (gmii_rx_dv),
        .gmii_rxd    (gmii_rxd),
        .eth_rst_n   (eth_rst_n),
        .eth_mdc     (eth_mdc),
        .eth_mdio    (eth_mdio)
    );

    // -------------------------------------------------------------------------
    // USB 1.1 Full-Speed Controller
    // -------------------------------------------------------------------------
    wire [31:0] usb_rdata;
    wire        usb_ready;

    usb_ctrl u_usb_ctrl (
        .clk_sys    (clk_sys),
        .rst_sys_n  (sys_rst_n),
        .clk_48m    (clk_48m),
        .mmio_req   (sel_usb && bus_req),
        .mmio_addr  (mem_addr[11:0]),
        .mmio_wdata (mem_wdata),
        .mmio_wstrb (mem_wstrb),
        .mmio_rdata (usb_rdata),
        .mmio_ready (usb_ready),
        .usb_dp     (usb_dp),
        .usb_dm     (usb_dm),
        .usb_pullup (usb_pullup)
    );

`endif

    // -------------------------------------------------------------------------
    // DDR3L (MIG 7-Series Native UI)
    // -------------------------------------------------------------------------
    wire [31:0]  ddr3_rdata;
    wire         ddr3_ready;
    wire         ui_clk;
    wire         ui_clk_sync_rst;
    wire [28:0]  app_addr;
    wire [2:0]   app_cmd;
    wire         app_en;
    wire         app_rdy;
    wire [255:0] app_wdf_data;
    wire         app_wdf_end;
    wire         app_wdf_wren;
    wire [31:0]  app_wdf_mask;
    wire         app_wdf_rdy;
    wire [255:0] app_rd_data;
    wire         app_rd_data_end;
    wire         app_rd_data_valid;

    ddr3_mig_bridge u_ddr3_bridge (
        .clk_sys             (clk_sys),
        .rst_sys_n           (sys_rst_n),
        .req_valid           (sel_ddr3 && bus_req),
        .req_addr            (mem_addr[29:0]),
        .req_wdata           (mem_wdata),
        .req_wstrb           (mem_wstrb),
        .rsp_rdata           (ddr3_rdata),
        .rsp_ready           (ddr3_ready),
        .ui_clk              (ui_clk),
        .ui_clk_sync_rst     (ui_clk_sync_rst),
        .init_calib_complete (ddr3_calib_done),
        .app_addr            (app_addr),
        .app_cmd             (app_cmd),
        .app_en              (app_en),
        .app_rdy             (app_rdy),
        .app_wdf_data        (app_wdf_data),
        .app_wdf_end         (app_wdf_end),
        .app_wdf_wren        (app_wdf_wren),
        .app_wdf_mask        (app_wdf_mask),
        .app_wdf_rdy         (app_wdf_rdy),
        .app_rd_data         (app_rd_data),
        .app_rd_data_end     (app_rd_data_end),
        .app_rd_data_valid   (app_rd_data_valid)
    );

`ifdef USE_MIG_IP
    mig_7series_0 u_mig_7series_0 (
        .ddr3_addr           (ddr3_addr),
        .ddr3_ba             (ddr3_ba),
        .ddr3_cas_n          (ddr3_cas_n),
        .ddr3_ck_n           (ddr3_ck_n),
        .ddr3_ck_p           (ddr3_ck_p),
        .ddr3_cke            (ddr3_cke),
        .ddr3_ras_n          (ddr3_ras_n),
        .ddr3_reset_n        (ddr3_reset_n),
        .ddr3_we_n           (ddr3_we_n),
        .ddr3_dq             (ddr3_dq),
        .ddr3_dqs_n          (ddr3_dqs_n),
        .ddr3_dqs_p          (ddr3_dqs_p),
        .init_calib_complete (ddr3_calib_done),
        .ddr3_cs_n           (ddr3_cs_n),
        .ddr3_dm             (ddr3_dm),
        .ddr3_odt            (ddr3_odt),
        .app_addr            (app_addr),
        .app_cmd             (app_cmd),
        .app_en              (app_en),
        .app_wdf_data        (app_wdf_data),
        .app_wdf_end         (app_wdf_end),
        .app_wdf_wren        (app_wdf_wren),
        .app_rd_data         (app_rd_data),
        .app_rd_data_end     (app_rd_data_end),
        .app_rd_data_valid   (app_rd_data_valid),
        .app_rdy             (app_rdy),
        .app_wdf_rdy         (app_wdf_rdy),
        .app_sr_req          (1'b0),
        .app_ref_req         (1'b0),
        .app_zq_req          (1'b0),
        .app_sr_active       (),
        .app_ref_ack         (),
        .app_zq_ack          (),
        .ui_clk              (ui_clk),
        .ui_clk_sync_rst     (ui_clk_sync_rst),
        .app_wdf_mask        (app_wdf_mask),
        .sys_clk_i           (clk_500m),
        .clk_200_ref         (clk_200m),
        .sys_rst             (~rst_n)     // MIG sys_rst is ACTIVE HIGH
    );
`elsif SIMULATION
    mig_native_sim u_mig_sim (
        .sys_clk_i           (clk_500m),
        .sys_rst             (~rst_n),
        .ui_clk              (ui_clk),
        .ui_clk_sync_rst     (ui_clk_sync_rst),
        .init_calib_complete (ddr3_calib_done),
        .app_addr            (app_addr),
        .app_cmd             (app_cmd),
        .app_en              (app_en),
        .app_rdy             (app_rdy),
        .app_wdf_data        (app_wdf_data),
        .app_wdf_end         (app_wdf_end),
        .app_wdf_wren        (app_wdf_wren),
        .app_wdf_mask        (app_wdf_mask),
        .app_wdf_rdy         (app_wdf_rdy),
        .app_rd_data         (app_rd_data),
        .app_rd_data_end     (app_rd_data_end),
        .app_rd_data_valid   (app_rd_data_valid)
    );
`else
    assign ui_clk            = clk_sys;
    assign ui_clk_sync_rst   = ~sys_rst_n;
    assign ddr3_calib_done   = 1'b0;
    assign app_rdy           = 1'b0;
    assign app_wdf_rdy       = 1'b0;
    assign app_rd_data       = 256'd0;
    assign app_rd_data_end   = 1'b0;
    assign app_rd_data_valid = 1'b0;
`endif

    // -------------------------------------------------------------------------
    // Bus Multiplexer & CPU Instance
    // -------------------------------------------------------------------------
    // In the SOC_MIN bring-up build the Ethernet and USB blocks are not
    // instantiated, so their address ranges must complete immediately instead of
    // waiting for a ready that never comes (main.c initialises both and would
    // otherwise hang on the first register access).
`ifdef SOC_MIN
    wire eth_sel_eff = 1'b0;
    wire usb_sel_eff = 1'b0;
`else
    wire eth_sel_eff = sel_eth;
    wire usb_sel_eff = sel_usb;
`endif

    always @(*) begin
        if (sel_bram) begin
            mem_rdata = bram_rdata;
            mem_ready = bram_ready;
        end else if (sel_sys) begin
            mem_rdata = sys_rdata;
            mem_ready = sys_ready;
        end else if (eth_sel_eff) begin
            mem_rdata = eth_rdata;
            mem_ready = eth_ready;
        end else if (usb_sel_eff) begin
            mem_rdata = usb_rdata;
            mem_ready = usb_ready;
        end else if (sel_ddr3) begin
            mem_rdata = ddr3_rdata;
            mem_ready = ddr3_ready;
        end else begin
            mem_rdata = 32'd0;
            mem_ready = bus_req;
        end
    end

    rv32i_core #(
        .RESET_ADDR (32'h0000_0000)
    ) u_cpu (
        .clk       (clk_sys),
        .rst_n     (sys_rst_n),
        .mem_addr  (mem_addr),
        .mem_wdata (mem_wdata),
        .mem_wstrb (mem_wstrb),
        .mem_rstrb (mem_rstrb),
        .mem_rdata (mem_rdata),
        .mem_ready (mem_ready),
        .trap      (cpu_trap)
    );

endmodule
