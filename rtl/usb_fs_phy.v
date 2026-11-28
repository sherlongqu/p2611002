// USB 1.1 Full-Speed (12 Mbps) Soft-PHY (48 MHz 4x oversampling)
// Handles NRZI encode/decode, bit-stuffing/unstuffing, SYNC, and EOP (SE0)
`timescale 1ns / 1ps

module usb_fs_phy (
    input  wire       clk_48m,
    input  wire       rst_n,

    // Differential USB pins (tristate)
    inout  wire       usb_dp,
    inout  wire       usb_dm,

    // Line state
    output wire       line_se0,
    output wire       line_j,
    output wire       line_k,

    // TX byte stream
    input  wire       tx_start,
    input  wire       tx_valid,
    input  wire [7:0] tx_data,
    output reg        tx_ready,
    output reg        tx_done,

    // RX byte stream
    output reg        rx_active,
    output reg        rx_valid,
    output reg  [7:0] rx_data,
    output reg        rx_eop
);

    reg dp_out, dm_out, oe;
    assign usb_dp = oe ? dp_out : 1'bz;
    assign usb_dm = oe ? dm_out : 1'bz;

    // 2-FF input synchronizer
    reg [1:0] dp_sync, dm_sync;
    always @(posedge clk_48m) begin
        if (!rst_n) begin
            dp_sync <= 2'b11;
            dm_sync <= 2'b00;
        end else begin
            dp_sync <= {dp_sync[0], usb_dp};
            dm_sync <= {dm_sync[0], usb_dm};
        end
    end

    wire dp_in = dp_sync[1];
    wire dm_in = dm_sync[1];

    assign line_se0 = (!dp_in && !dm_in);
    assign line_j   = (dp_in && !dm_in);
    assign line_k   = (!dp_in && dm_in);

    // -------------------------------------------------------------------------
    // TX Engine (12 Mbps = 1 bit every 4 clk_48m cycles)
    // -------------------------------------------------------------------------
    localparam [2:0] TX_IDLE = 3'd0,
                     TX_SYNC = 3'd1,
                     TX_DATA = 3'd2,
                     TX_EOP0 = 3'd3,
                     TX_EOP1 = 3'd4,
                     TX_EOPJ = 3'd5;

    reg [2:0] tx_state;
    reg [1:0] tx_div;
    reg [2:0] tx_bit_cnt;
    reg [2:0] tx_ones_cnt;
    reg [7:0] tx_shift;
    reg       tx_nrzi_j;
    reg       tx_has_byte;

    always @(posedge clk_48m) begin
        if (!rst_n) begin
            tx_state    <= TX_IDLE;
            tx_div      <= 2'd0;
            tx_bit_cnt  <= 3'd0;
            tx_ones_cnt <= 3'd0;
            tx_shift    <= 8'd0;
            tx_nrzi_j   <= 1'b1;
            tx_has_byte <= 1'b0;
            tx_ready    <= 1'b0;
            tx_done     <= 1'b0;
            oe          <= 1'b0;
            dp_out      <= 1'b1;
            dm_out      <= 1'b0;
        end else begin
            tx_ready <= 1'b0;
            tx_done  <= 1'b0;

            if (tx_state == TX_IDLE) begin
                oe        <= 1'b0;
                tx_nrzi_j <= 1'b1;
                if (tx_start) begin
                    tx_state    <= TX_SYNC;
                    tx_div      <= 2'd0;
                    tx_bit_cnt  <= 3'd0;
                    tx_ones_cnt <= 3'd0;
                    tx_shift    <= 8'h80; // USB SYNC byte (LSB first: 00000001 -> KJKJKJKK)
                    oe          <= 1'b1;
                end
            end else begin
                tx_div <= tx_div + 2'd1;
                if (tx_div == 2'd0) begin
                    case (tx_state)
                        TX_SYNC: begin
                            // NRZI: 0 toggles, 1 holds
                            if (!tx_shift[0])
                                tx_nrzi_j <= ~tx_nrzi_j;
                            dp_out <= (!tx_shift[0]) ? ~tx_nrzi_j : tx_nrzi_j;
                            dm_out <= (!tx_shift[0]) ? tx_nrzi_j : ~tx_nrzi_j;
                            tx_shift <= {1'b0, tx_shift[7:1]};
                            if (tx_bit_cnt == 3'd7) begin
                                tx_bit_cnt <= 3'd0;
                                if (tx_valid) begin
                                    tx_shift    <= tx_data;
                                    tx_ready    <= 1'b1;
                                    tx_state    <= TX_DATA;
                                end else begin
                                    tx_state <= TX_EOP0;
                                end
                            end else begin
                                tx_bit_cnt <= tx_bit_cnt + 3'd1;
                            end
                        end

                        TX_DATA: begin
                            if (tx_ones_cnt == 3'd6) begin
                                // Stuff a '0' bit (toggle NRZI)
                                tx_nrzi_j   <= ~tx_nrzi_j;
                                dp_out      <= ~tx_nrzi_j;
                                dm_out      <= tx_nrzi_j;
                                tx_ones_cnt <= 3'd0;
                            end else begin
                                if (!tx_shift[0]) begin
                                    tx_nrzi_j   <= ~tx_nrzi_j;
                                    dp_out      <= ~tx_nrzi_j;
                                    dm_out      <= tx_nrzi_j;
                                    tx_ones_cnt <= 3'd0;
                                end else begin
                                    dp_out      <= tx_nrzi_j;
                                    dm_out      <= ~tx_nrzi_j;
                                    tx_ones_cnt <= tx_ones_cnt + 3'd1;
                                end
                                tx_shift <= {1'b0, tx_shift[7:1]};
                                if (tx_bit_cnt == 3'd7) begin
                                    tx_bit_cnt <= 3'd0;
                                    if (tx_valid) begin
                                        tx_shift <= tx_data;
                                        tx_ready <= 1'b1;
                                    end else begin
                                        tx_state <= TX_EOP0;
                                    end
                                end else begin
                                    tx_bit_cnt <= tx_bit_cnt + 3'd1;
                                end
                            end
                        end

                        TX_EOP0: begin
                            dp_out   <= 1'b0;
                            dm_out   <= 1'b0;
                            tx_state <= TX_EOP1;
                        end
                        TX_EOP1: begin
                            dp_out   <= 1'b0;
                            dm_out   <= 1'b0;
                            tx_state <= TX_EOPJ;
                        end
                        TX_EOPJ: begin
                            dp_out   <= 1'b1;
                            dm_out   <= 1'b0;
                            tx_done  <= 1'b1;
                            tx_state <= TX_IDLE;
                        end
                        default: tx_state <= TX_IDLE;
                    endcase
                end
            end
        end
    end

    // -------------------------------------------------------------------------
    // RX Engine (DPLL 4x oversampling)
    // -------------------------------------------------------------------------
    reg [1:0] rx_phase;
    reg       rx_prev_j;
    reg [7:0] rx_sync_sr;
    reg [7:0] rx_byte_sr;
    reg [2:0] rx_bit_cnt;
    reg [2:0] rx_ones_cnt;
    reg       rx_synced;

    always @(posedge clk_48m) begin
        if (!rst_n) begin
            rx_active   <= 1'b0;
            rx_valid    <= 1'b0;
            rx_data     <= 8'd0;
            rx_eop      <= 1'b0;
            rx_phase    <= 2'd0;
            rx_prev_j   <= 1'b1;
            rx_sync_sr  <= 8'd0;
            rx_byte_sr  <= 8'd0;
            rx_bit_cnt  <= 3'd0;
            rx_ones_cnt <= 3'd0;
            rx_synced   <= 1'b0;
        end else begin
            rx_valid <= 1'b0;
            rx_eop   <= 1'b0;

            if (oe) begin
                // Ignore own transmissions
                rx_active <= 1'b0;
                rx_synced <= 1'b0;
                rx_prev_j <= 1'b1;
            end else begin
                if (line_j != rx_prev_j && !line_se0)
                    rx_phase <= 2'd1;
                else
                    rx_phase <= rx_phase + 2'd1;

                if (rx_phase == 2'd2) begin
                    if (line_se0) begin
                        if (rx_synced) begin
                            rx_eop    <= 1'b1;
                            rx_active <= 1'b0;
                            rx_synced <= 1'b0;
                        end
                    end else begin : rx_bit_sample
                        reg bit_val;
                        bit_val = (line_j == rx_prev_j);
                        rx_prev_j <= line_j;

                        if (!rx_synced) begin
                            rx_sync_sr <= {bit_val, rx_sync_sr[7:1]};
                            if ({bit_val, rx_sync_sr[7:1]} == 8'h80) begin
                                rx_synced   <= 1'b1;
                                rx_active   <= 1'b1;
                                rx_bit_cnt  <= 3'd0;
                                rx_ones_cnt <= 3'd0;
                            end
                        end else begin
                            if (rx_ones_cnt == 3'd6) begin
                                // Drop stuffed '0' bit
                                rx_ones_cnt <= 3'd0;
                            end else begin
                                rx_ones_cnt <= bit_val ? (rx_ones_cnt + 3'd1) : 3'd0;
                                rx_byte_sr  <= {bit_val, rx_byte_sr[7:1]};
                                if (rx_bit_cnt == 3'd7) begin
                                    rx_data    <= {bit_val, rx_byte_sr[7:1]};
                                    rx_valid   <= 1'b1;
                                    rx_bit_cnt <= 3'd0;
                                end else begin
                                    rx_bit_cnt <= rx_bit_cnt + 3'd1;
                                end
                            end
                        end
                    end
                end
            end
        end
    end

endmodule
