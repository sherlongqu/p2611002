// USB 1.1 Full-Speed Controller with MMIO & 256-Byte Packet Buffers
// MMIO Map (0x1000_2000 - 0x1000_2FFF):
//   0x000 : USB_CTRL     (W1P: [0] tx_start, [1] rx_ack, RW: [2] pullup_en)
//   0x004 : USB_STATUS   (R: [0] tx_busy, [1] rx_ready, [2] se0, [3] j, [4] k)
//   0x008 : USB_TX_LEN   (RW: [7:0] tx byte count)
//   0x00C : USB_RX_LEN   (R: [7:0] rx byte count)
//   0x010 : USB_DEV_ADDR (RW: [6:0] USB device address)
//   0x800 - 0x8FF : Packet Buffer (W -> TX buffer, R -> RX buffer)
`timescale 1ns / 1ps

module usb_ctrl (
    input  wire        clk_sys,
    input  wire        rst_sys_n,
    input  wire        clk_48m,

    // MMIO
    input  wire        mmio_req,
    input  wire [11:0] mmio_addr,
    input  wire [31:0] mmio_wdata,
    input  wire [3:0]  mmio_wstrb,
    output reg  [31:0] mmio_rdata,
    output reg         mmio_ready,

    // USB physical pins
    inout  wire        usb_dp,
    inout  wire        usb_dm,
    output reg         usb_pullup
);

    reg [31:0] tx_buf [0:63];
    reg [31:0] rx_buf [0:63];

    reg [7:0] tx_len_reg;
    reg [7:0] rx_len_reg;
    reg [6:0] dev_addr_reg;
    reg       tx_busy_sys;
    reg       rx_ready_sys;

    reg       tx_start_toggle;
    reg       tx_done_toggle;
    reg       rx_done_toggle;
    reg       rx_ack_toggle;
    reg [7:0] rx_len_lat;

    reg tx_done_s1, tx_done_s2, tx_done_prev;
    reg rx_done_s1, rx_done_s2, rx_done_prev;

    wire line_se0, line_j, line_k;

    // -------------------------------------------------------------------------
    // CPU MMIO Interface
    // -------------------------------------------------------------------------
    wire [5:0] buf_word_addr = mmio_addr[7:2];

    always @(posedge clk_sys) begin
        if (!rst_sys_n) begin
            mmio_ready      <= 1'b0;
            mmio_rdata      <= 32'd0;
            usb_pullup      <= 1'b0;
            tx_len_reg      <= 8'd0;
            rx_len_reg      <= 8'd0;
            dev_addr_reg    <= 7'd0;
            tx_busy_sys     <= 1'b0;
            rx_ready_sys    <= 1'b0;
            tx_start_toggle <= 1'b0;
            rx_ack_toggle   <= 1'b0;
            tx_done_s1      <= 1'b0;
            tx_done_s2      <= 1'b0;
            tx_done_prev    <= 1'b0;
            rx_done_s1      <= 1'b0;
            rx_done_s2      <= 1'b0;
            rx_done_prev    <= 1'b0;
        end else begin
            mmio_ready <= 1'b0;

            tx_done_s1   <= tx_done_toggle;
            tx_done_s2   <= tx_done_s1;
            tx_done_prev <= tx_done_s2;
            if (tx_done_s2 != tx_done_prev)
                tx_busy_sys <= 1'b0;

            rx_done_s1   <= rx_done_toggle;
            rx_done_s2   <= rx_done_s1;
            rx_done_prev <= rx_done_s2;
            if (rx_done_s2 != rx_done_prev) begin
                rx_ready_sys <= 1'b1;
                rx_len_reg   <= rx_len_lat;
            end

            if (mmio_req && !mmio_ready) begin
                mmio_ready <= 1'b1;
                if (mmio_addr[11]) begin
                    if (|mmio_wstrb) begin
                        if (mmio_wstrb[0]) tx_buf[buf_word_addr][7:0]   <= mmio_wdata[7:0];
                        if (mmio_wstrb[1]) tx_buf[buf_word_addr][15:8]  <= mmio_wdata[15:8];
                        if (mmio_wstrb[2]) tx_buf[buf_word_addr][23:16] <= mmio_wdata[23:16];
                        if (mmio_wstrb[3]) tx_buf[buf_word_addr][31:24] <= mmio_wdata[31:24];
                    end
                    mmio_rdata <= rx_buf[buf_word_addr];
                end else begin
                    case (mmio_addr[7:0])
                        8'h00: begin
                            if (|mmio_wstrb) begin
                                usb_pullup <= mmio_wdata[2];
                                if (mmio_wdata[0] && !tx_busy_sys) begin
                                    tx_busy_sys     <= 1'b1;
                                    tx_start_toggle <= ~tx_start_toggle;
                                end
                                if (mmio_wdata[1]) begin
                                    rx_ready_sys  <= 1'b0;
                                    rx_ack_toggle <= ~rx_ack_toggle;
                                end
                            end
                            mmio_rdata <= {29'd0, usb_pullup, 2'b00};
                        end
                        8'h04: mmio_rdata <= {27'd0, line_k, line_j, line_se0, rx_ready_sys, tx_busy_sys};
                        8'h08: begin
                            if (|mmio_wstrb) tx_len_reg <= mmio_wdata[7:0];
                            mmio_rdata <= {24'd0, tx_len_reg};
                        end
                        8'h0C: mmio_rdata <= {24'd0, rx_len_reg};
                        8'h10: begin
                            if (|mmio_wstrb) dev_addr_reg <= mmio_wdata[6:0];
                            mmio_rdata <= {25'd0, dev_addr_reg};
                        end
                        default: mmio_rdata <= 32'd0;
                    endcase
                end
            end
        end
    end

    // -------------------------------------------------------------------------
    // 48 MHz USB PHY Interface
    // -------------------------------------------------------------------------
    reg        phy_tx_start;
    wire       phy_tx_ready;
    wire       phy_tx_done;
    wire       phy_rx_active;
    wire       phy_rx_valid;
    wire [7:0] phy_rx_data;
    wire       phy_rx_eop;

    reg [7:0] tx_idx;
    reg [7:0] tx_target;
    reg       tx_active_48;
    reg       tx_s1, tx_s2, tx_prev;

    wire [31:0] tx_word = tx_buf[tx_idx[7:2]];
    wire [7:0]  tx_byte = (tx_idx[1:0] == 2'd0) ? tx_word[7:0]   :
                          (tx_idx[1:0] == 2'd1) ? tx_word[15:8]  :
                          (tx_idx[1:0] == 2'd2) ? tx_word[23:16] : tx_word[31:24];

    usb_fs_phy u_phy (
        .clk_48m   (clk_48m),
        .rst_n     (rst_sys_n),
        .usb_dp    (usb_dp),
        .usb_dm    (usb_dm),
        .line_se0  (line_se0),
        .line_j    (line_j),
        .line_k    (line_k),
        .tx_start  (phy_tx_start),
        .tx_valid  (tx_active_48 && (tx_idx < tx_target)),
        .tx_data   (tx_byte),
        .tx_ready  (phy_tx_ready),
        .tx_done   (phy_tx_done),
        .rx_active (phy_rx_active),
        .rx_valid  (phy_rx_valid),
        .rx_data   (phy_rx_data),
        .rx_eop    (phy_rx_eop)
    );

    reg [7:0] rx_cnt_48;
    reg       rx_busy_48;
    reg       rx_ack_s1, rx_ack_s2, rx_ack_prev;

    always @(posedge clk_48m) begin
        if (!rst_sys_n) begin
            phy_tx_start   <= 1'b0;
            tx_idx         <= 8'd0;
            tx_target      <= 8'd0;
            tx_active_48   <= 1'b0;
            tx_s1          <= 1'b0;
            tx_s2          <= 1'b0;
            tx_prev        <= 1'b0;
            tx_done_toggle <= 1'b0;
            rx_cnt_48      <= 8'd0;
            rx_busy_48     <= 1'b0;
            rx_ack_s1      <= 1'b0;
            rx_ack_s2      <= 1'b0;
            rx_ack_prev    <= 1'b0;
            rx_done_toggle <= 1'b0;
            rx_len_lat     <= 8'd0;
        end else begin
            phy_tx_start <= 1'b0;

            tx_s1   <= tx_start_toggle;
            tx_s2   <= tx_s1;
            tx_prev <= tx_s2;

            if (!tx_active_48 && (tx_s2 != tx_prev)) begin
                tx_active_48 <= 1'b1;
                tx_idx       <= 8'd0;
                tx_target    <= tx_len_reg;
                phy_tx_start <= 1'b1;
            end else if (tx_active_48) begin
                if (phy_tx_ready && tx_idx < tx_target)
                    tx_idx <= tx_idx + 8'd1;
                if (phy_tx_done) begin
                    tx_active_48   <= 1'b0;
                    tx_done_toggle <= ~tx_done_toggle;
                end
            end

            rx_ack_s1   <= rx_ack_toggle;
            rx_ack_s2   <= rx_ack_s1;
            rx_ack_prev <= rx_ack_s2;
            if (rx_ack_s2 != rx_ack_prev) begin
                rx_busy_48 <= 1'b0;
                rx_cnt_48  <= 8'd0;
            end

            if (!rx_busy_48) begin
                if (phy_rx_valid && rx_cnt_48 < 8'd255) begin
                    case (rx_cnt_48[1:0])
                        2'd0: rx_buf[rx_cnt_48[7:2]][7:0]   <= phy_rx_data;
                        2'd1: rx_buf[rx_cnt_48[7:2]][15:8]  <= phy_rx_data;
                        2'd2: rx_buf[rx_cnt_48[7:2]][23:16] <= phy_rx_data;
                        2'd3: rx_buf[rx_cnt_48[7:2]][31:24] <= phy_rx_data;
                    endcase
                    rx_cnt_48 <= rx_cnt_48 + 8'd1;
                end
                if (phy_rx_eop && rx_cnt_48 > 8'd0) begin
                    rx_busy_48     <= 1'b1;
                    rx_len_lat     <= rx_cnt_48;
                    rx_done_toggle <= ~rx_done_toggle;
                    rx_cnt_48      <= 8'd0;
                end
            end
        end
    end

endmodule
