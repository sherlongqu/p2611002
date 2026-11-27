// Gigabit Ethernet MAC with 2KB TX/RX Packet Buffers, Auto Preamble/FCS, & MDIO
// MMIO Map (offset 0x000 - 0xFFF):
//   0x000 : ETH_CTRL      (W: [0] tx_start, [1] rx_ack, RW: [2] phy_rst_n)
//   0x004 : ETH_STATUS    (R: [0] tx_busy, [1] rx_ready, [2] rx_crc_err)
//   0x008 : ETH_TX_LEN    (RW: [10:0] payload length excluding preamble/FCS)
//   0x00C : ETH_RX_LEN    (R: [10:0] received length excluding FCS)
//   0x010 : ETH_MDIO_CTRL (RW: [4:0] reg, [9:5] phy, [10] rw, W1P: [11] start, R: [31] busy)
//   0x014 : ETH_MDIO_DATA (RW: [15:0] mdio data)
//   0x800 - 0xFFF : Packet Buffer (W -> TX buffer, R -> RX buffer)
`timescale 1ns / 1ps

module eth_mac (
    input  wire        clk_sys,
    input  wire        rst_sys_n,
    input  wire        clk_125m,

    // MMIO bus (clk_sys domain)
    input  wire        mmio_req,
    input  wire [11:0] mmio_addr,
    input  wire [31:0] mmio_wdata,
    input  wire [3:0]  mmio_wstrb,
    output reg  [31:0] mmio_rdata,
    output reg         mmio_ready,

    // GMII TX (clk_125m domain)
    output reg         gmii_tx_en,
    output reg  [7:0]  gmii_txd,

    // GMII RX (gmii_rx_clk domain)
    input  wire        gmii_rx_clk,
    input  wire        gmii_rx_dv,
    input  wire [7:0]  gmii_rxd,

    // PHY control & MDIO
    output reg         eth_rst_n,
    output wire        eth_mdc,
    inout  wire        eth_mdio
);

    // 2 KB TX & RX packet buffers (512 x 32-bit words)
    reg [31:0] tx_buf [0:511];
    reg [31:0] rx_buf [0:511];

    reg [10:0] tx_len_reg;
    reg [10:0] rx_len_reg;
    reg        tx_busy_sys;
    reg        rx_ready_sys;
    reg        rx_crc_err_sys;

    // MDIO registers
    reg        mdio_start;
    reg        mdio_rw;
    reg [4:0]  mdio_phy;
    reg [4:0]  mdio_reg;
    reg [15:0] mdio_wdata_reg;
    wire [15:0] mdio_rdata_wire;
    wire       mdio_busy_wire;

    eth_mdio u_mdio (
        .clk      (clk_sys),
        .rst_n    (rst_sys_n),
        .start    (mdio_start),
        .rw       (mdio_rw),
        .phy_addr (mdio_phy),
        .reg_addr (mdio_reg),
        .wdata    (mdio_wdata_reg),
        .rdata    (mdio_rdata_wire),
        .busy     (mdio_busy_wire),
        .mdc      (eth_mdc),
        .mdio     (eth_mdio)
    );

    // CDC toggles
    reg tx_start_toggle;
    reg tx_done_toggle;
    reg rx_done_toggle;
    reg rx_ack_toggle;

    reg tx_done_s1, tx_done_s2, tx_done_prev;
    reg rx_done_s1, rx_done_s2, rx_done_prev;
    reg rx_crc_err_lat;
    reg [10:0] rx_len_lat;

    // -------------------------------------------------------------------------
    // CPU MMIO Interface (clk_sys)
    // -------------------------------------------------------------------------
    wire [8:0] buf_word_addr = mmio_addr[10:2];

    always @(posedge clk_sys) begin
        if (!rst_sys_n) begin
            mmio_ready      <= 1'b0;
            mmio_rdata      <= 32'd0;
            eth_rst_n       <= 1'b1;
            tx_len_reg      <= 11'd60;
            tx_busy_sys     <= 1'b0;
            rx_ready_sys    <= 1'b0;
            rx_crc_err_sys  <= 1'b0;
            rx_len_reg      <= 11'd0;
            tx_start_toggle <= 1'b0;
            rx_ack_toggle   <= 1'b0;
            tx_done_s1      <= 1'b0;
            tx_done_s2      <= 1'b0;
            tx_done_prev    <= 1'b0;
            rx_done_s1      <= 1'b0;
            rx_done_s2      <= 1'b0;
            rx_done_prev    <= 1'b0;
            mdio_start      <= 1'b0;
            mdio_rw         <= 1'b1;
            mdio_phy        <= 5'd0;
            mdio_reg        <= 5'd0;
            mdio_wdata_reg  <= 16'd0;
        end else begin
            mmio_ready <= 1'b0;
            mdio_start <= 1'b0;

            tx_done_s1   <= tx_done_toggle;
            tx_done_s2   <= tx_done_s1;
            tx_done_prev <= tx_done_s2;
            if (tx_done_s2 != tx_done_prev)
                tx_busy_sys <= 1'b0;

            rx_done_s1   <= rx_done_toggle;
            rx_done_s2   <= rx_done_s1;
            rx_done_prev <= rx_done_s2;
            if (rx_done_s2 != rx_done_prev) begin
                rx_ready_sys   <= 1'b1;
                rx_len_reg     <= rx_len_lat;
                rx_crc_err_sys <= rx_crc_err_lat;
            end

            if (mmio_req && !mmio_ready) begin
                mmio_ready <= 1'b1;
                if (mmio_addr[11]) begin
                    // 0x800 - 0xFFF: Packet Buffer Window
                    if (|mmio_wstrb) begin
                        if (mmio_wstrb[0]) tx_buf[buf_word_addr][7:0]   <= mmio_wdata[7:0];
                        if (mmio_wstrb[1]) tx_buf[buf_word_addr][15:8]  <= mmio_wdata[15:8];
                        if (mmio_wstrb[2]) tx_buf[buf_word_addr][23:16] <= mmio_wdata[23:16];
                        if (mmio_wstrb[3]) tx_buf[buf_word_addr][31:24] <= mmio_wdata[31:24];
                    end
                    mmio_rdata <= rx_buf[buf_word_addr];
                end else begin
                    case (mmio_addr[7:0])
                        8'h00: begin // ETH_CTRL
                            if (|mmio_wstrb) begin
                                eth_rst_n <= mmio_wdata[2];
                                if (mmio_wdata[0] && !tx_busy_sys) begin
                                    tx_busy_sys     <= 1'b1;
                                    tx_start_toggle <= ~tx_start_toggle;
                                end
                                if (mmio_wdata[1]) begin
                                    rx_ready_sys   <= 1'b0;
                                    rx_crc_err_sys <= 1'b0;
                                    rx_ack_toggle  <= ~rx_ack_toggle;
                                end
                            end
                            mmio_rdata <= {29'd0, eth_rst_n, 2'b00};
                        end
                        8'h04: mmio_rdata <= {29'd0, rx_crc_err_sys, rx_ready_sys, tx_busy_sys};
                        8'h08: begin
                            if (|mmio_wstrb) tx_len_reg <= mmio_wdata[10:0];
                            mmio_rdata <= {21'd0, tx_len_reg};
                        end
                        8'h0C: mmio_rdata <= {21'd0, rx_len_reg};
                        8'h10: begin
                            if (|mmio_wstrb) begin
                                mdio_reg   <= mmio_wdata[4:0];
                                mdio_phy   <= mmio_wdata[9:5];
                                mdio_rw    <= mmio_wdata[10];
                                mdio_start <= mmio_wdata[11];
                            end
                            mmio_rdata <= {mdio_busy_wire, 20'd0, mdio_rw, mdio_phy, mdio_reg};
                        end
                        8'h14: begin
                            if (|mmio_wstrb) mdio_wdata_reg <= mmio_wdata[15:0];
                            mmio_rdata <= {16'd0, mdio_rdata_wire};
                        end
                        default: mmio_rdata <= 32'd0;
                    endcase
                end
            end
        end
    end

    // -------------------------------------------------------------------------
    // TX State Machine (clk_125m domain)
    // -------------------------------------------------------------------------
    localparam [2:0] TX_IDLE = 3'd0,
                     TX_PRE  = 3'd1,
                     TX_DATA = 3'd2,
                     TX_PAD  = 3'd3,
                     TX_FCS  = 3'd4,
                     TX_IFG  = 3'd5;

    reg [2:0]  tx_state;
    reg [10:0] tx_cnt;
    reg [10:0] tx_target_len;
    reg        tx_s1, tx_s2, tx_prev;

    reg        tx_crc_init;
    reg        tx_crc_en;
    reg [7:0]  tx_crc_din;
    wire [31:0] tx_crc_fcs;

    eth_crc32 u_tx_crc (
        .clk      (clk_125m),
        .rst_n    (rst_sys_n),
        .crc_init (tx_crc_init),
        .crc_en   (tx_crc_en),
        .data_in  (tx_crc_din),
        .crc_reg  (),
        .crc_fcs  (tx_crc_fcs)
    );

    wire [31:0] tx_word = tx_buf[tx_cnt[10:2]];
    wire [7:0]  tx_byte = (tx_cnt[1:0] == 2'd0) ? tx_word[7:0]   :
                          (tx_cnt[1:0] == 2'd1) ? tx_word[15:8]  :
                          (tx_cnt[1:0] == 2'd2) ? tx_word[23:16] : tx_word[31:24];

    always @(posedge clk_125m) begin
        if (!rst_sys_n) begin
            tx_state       <= TX_IDLE;
            gmii_tx_en     <= 1'b0;
            gmii_txd       <= 8'd0;
            tx_cnt         <= 11'd0;
            tx_target_len  <= 11'd60;
            tx_s1          <= 1'b0;
            tx_s2          <= 1'b0;
            tx_prev        <= 1'b0;
            tx_done_toggle <= 1'b0;
            tx_crc_init    <= 1'b1;
            tx_crc_en      <= 1'b0;
            tx_crc_din     <= 8'd0;
        end else begin
            tx_s1       <= tx_start_toggle;
            tx_s2       <= tx_s1;
            tx_prev     <= tx_s2;
            tx_crc_init <= 1'b0;
            tx_crc_en   <= 1'b0;

            case (tx_state)
                TX_IDLE: begin
                    gmii_tx_en <= 1'b0;
                    gmii_txd   <= 8'd0;
                    if (tx_s2 != tx_prev) begin
                        tx_target_len <= (tx_len_reg < 11'd1) ? 11'd1 : tx_len_reg;
                        tx_cnt        <= 11'd0;
                        tx_crc_init   <= 1'b1;
                        tx_state      <= TX_PRE;
                    end
                end

                TX_PRE: begin
                    gmii_tx_en <= 1'b1;
                    gmii_txd   <= (tx_cnt == 11'd7) ? 8'hD5 : 8'h55;
                    if (tx_cnt == 11'd7) begin
                        tx_cnt   <= 11'd0;
                        tx_state <= TX_DATA;
                    end else begin
                        tx_cnt <= tx_cnt + 11'd1;
                    end
                end

                TX_DATA: begin
                    gmii_tx_en <= 1'b1;
                    gmii_txd   <= tx_byte;
                    tx_crc_en  <= 1'b1;
                    tx_crc_din <= tx_byte;
                    if (tx_cnt == tx_target_len - 11'd1) begin
                        tx_cnt   <= tx_cnt + 11'd1;
                        tx_state <= (tx_target_len < 11'd60) ? TX_PAD : TX_FCS;
                        if (tx_target_len >= 11'd60)
                            tx_cnt <= 11'd0;
                    end else begin
                        tx_cnt <= tx_cnt + 11'd1;
                    end
                end

                TX_PAD: begin
                    gmii_tx_en <= 1'b1;
                    gmii_txd   <= 8'h00;
                    tx_crc_en  <= 1'b1;
                    tx_crc_din <= 8'h00;
                    if (tx_cnt == 11'd59) begin
                        tx_cnt   <= 11'd0;
                        tx_state <= TX_FCS;
                    end else begin
                        tx_cnt <= tx_cnt + 11'd1;
                    end
                end

                TX_FCS: begin
                    gmii_tx_en <= 1'b1;
                    case (tx_cnt[1:0])
                        2'd0: gmii_txd <= tx_crc_fcs[7:0];
                        2'd1: gmii_txd <= tx_crc_fcs[15:8];
                        2'd2: gmii_txd <= tx_crc_fcs[23:16];
                        2'd3: gmii_txd <= tx_crc_fcs[31:24];
                    endcase
                    if (tx_cnt == 11'd3) begin
                        tx_cnt   <= 11'd0;
                        tx_state <= TX_IFG;
                    end else begin
                        tx_cnt <= tx_cnt + 11'd1;
                    end
                end

                TX_IFG: begin
                    gmii_tx_en <= 1'b0;
                    gmii_txd   <= 8'd0;
                    if (tx_cnt == 11'd11) begin
                        tx_done_toggle <= ~tx_done_toggle;
                        tx_state       <= TX_IDLE;
                    end else begin
                        tx_cnt <= tx_cnt + 11'd1;
                    end
                end

                default: tx_state <= TX_IDLE;
            endcase
        end
    end

    // -------------------------------------------------------------------------
    // RX State Machine (gmii_rx_clk domain)
    // -------------------------------------------------------------------------
    localparam [1:0] RX_IDLE = 2'd0,
                     RX_DATA = 2'd1,
                     RX_DONE = 2'd2;

    reg [1:0]  rx_state;
    reg [10:0] rx_cnt;
    reg        rx_busy_buf;
    reg        rx_ack_s1, rx_ack_s2, rx_ack_prev;

    reg        rx_crc_init;
    reg        rx_crc_en;
    reg [7:0]  rx_crc_din;
    wire [31:0] rx_crc_reg;

    eth_crc32 u_rx_crc (
        .clk      (gmii_rx_clk),
        .rst_n    (rst_sys_n),
        .crc_init (rx_crc_init),
        .crc_en   (rx_crc_en),
        .data_in  (rx_crc_din),
        .crc_reg  (rx_crc_reg),
        .crc_fcs  ()
    );

    // IEEE 802.3 CRC32 magic residue after valid frame + 4-byte FCS
    localparam [31:0] CRC32_MAGIC = 32'h2144_DF1C;

    always @(posedge gmii_rx_clk) begin
        if (!rst_sys_n) begin
            rx_state       <= RX_IDLE;
            rx_cnt         <= 11'd0;
            rx_busy_buf    <= 1'b0;
            rx_ack_s1      <= 1'b0;
            rx_ack_s2      <= 1'b0;
            rx_ack_prev    <= 1'b0;
            rx_done_toggle <= 1'b0;
            rx_len_lat     <= 11'd0;
            rx_crc_err_lat <= 1'b0;
            rx_crc_init    <= 1'b1;
            rx_crc_en      <= 1'b0;
            rx_crc_din     <= 8'd0;
        end else begin
            rx_ack_s1   <= rx_ack_toggle;
            rx_ack_s2   <= rx_ack_s1;
            rx_ack_prev <= rx_ack_s2;
            rx_crc_init <= 1'b0;
            rx_crc_en   <= 1'b0;

            if (rx_ack_s2 != rx_ack_prev)
                rx_busy_buf <= 1'b0;

            case (rx_state)
                RX_IDLE: begin
                    if (gmii_rx_dv && gmii_rxd == 8'hD5 && !rx_busy_buf) begin
                        rx_cnt      <= 11'd0;
                        rx_crc_init <= 1'b1;
                        rx_state    <= RX_DATA;
                    end
                end

                RX_DATA: begin
                    if (gmii_rx_dv) begin
                        if (rx_cnt < 11'd1536) begin
                            case (rx_cnt[1:0])
                                2'd0: rx_buf[rx_cnt[10:2]][7:0]   <= gmii_rxd;
                                2'd1: rx_buf[rx_cnt[10:2]][15:8]  <= gmii_rxd;
                                2'd2: rx_buf[rx_cnt[10:2]][23:16] <= gmii_rxd;
                                2'd3: rx_buf[rx_cnt[10:2]][31:24] <= gmii_rxd;
                            endcase
                            rx_cnt <= rx_cnt + 11'd1;
                        end
                        rx_crc_en  <= 1'b1;
                        rx_crc_din <= gmii_rxd;
                    end else begin
                        rx_state <= RX_DONE;
                    end
                end

                RX_DONE: begin
                    if (rx_cnt >= 11'd64) begin
                        rx_len_lat     <= rx_cnt - 11'd4;
                        rx_crc_err_lat <= (rx_crc_reg != CRC32_MAGIC);
                        rx_busy_buf    <= 1'b1;
                        rx_done_toggle <= ~rx_done_toggle;
                    end
                    rx_state <= RX_IDLE;
                end

                default: rx_state <= RX_IDLE;
            endcase
        end
    end

endmodule
