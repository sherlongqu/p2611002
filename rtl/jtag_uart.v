// JTAG UART: a console over the JTAG chain, no pins required.
//
// The CPU side mirrors the uart_tx/uart_rx interface: bytes written to UART_DATA
// (tx_start/tx_data) are captured into a FIFO that the host reads through a
// BSCANE2 register, and bytes the host pushes are handed to the CPU as if they
// had arrived on the UART pins.  This lets the SoC print a console on a core
// board whose UART pins are not wired to anything.
//
// Register protocol (USER1, IR 0x02).  Bits [11:8] of the shifted-in word
// select the operation (payload in [7:0]); the selector is latched on Update-DR
// and the value is returned by the *next* DR access:
//
//   sel 0 : status word
//             [31:28] magic = 0x5
//             [27:24] 0
//             [23:16] tx_count   (bytes waiting to be read)
//             [15]    rx_pending (a host byte is waiting for the CPU)
//             [14]    tx_full
//             [13:12] 0
//             [11:8]  0
//             [7:0]   head_byte  (next byte, without consuming it)
//   sel 1 : next four captured bytes (32-bit word, no side effect)
//   sel 2 : pop four captured bytes (on Update-DR)
//   sel 4 : pop one captured byte   (on Update-DR)
//   sel 3 : push one byte to the CPU (bits [7:0], on Update-DR)
//
// Reading status does not consume anything, so a lost status read is harmless;
// only an explicit sel 2 advances the read pointer.
`timescale 1ns / 1ps

module jtag_uart #(
    parameter integer FIFO_AW = 11         // 2048 byte capture FIFO
) (
    input  wire       clk,                 // system clock (CPU side)
    input  wire       rst_n,

    // tap on the CPU's UART writes
    input  wire       tx_start,
    input  wire [7:0] tx_data,

    // byte received from the host, presented like a UART receive
    output reg        rx_valid,
    output wire [7:0] rx_data,
    input  wire       rx_clear
);

    // ------------------------------------------------------------------ TX FIFO
    // Written on clk, read on the JTAG clock.  A distributed RAM gives an
    // asynchronous read port, which keeps the two clock domains from having to
    // handshake per byte; the pointer is only compared for status reporting.
    localparam integer DEPTH = (1 << FIFO_AW);

    reg [7:0] mem [0:DEPTH-1];
    reg [FIFO_AW-1:0] wptr = 0;
    reg [FIFO_AW-1:0] rptr = 0;

    always @(posedge clk) begin
        if (tx_start) begin
            mem[wptr] <= tx_data;
            wptr      <= wptr + 1'b1;
        end
    end

    wire [FIFO_AW-1:0] rptr_next = rptr + 1'b1;
    wire [FIFO_AW-1:0] rptr_next4 = rptr + 3'd4;   // 2'd4 would truncate to 0
    wire [7:0] head_byte = mem[rptr];
    wire [31:0] head_word = {mem[rptr + 2'd3], mem[rptr + 2'd2],
                             mem[rptr + 2'd1], mem[rptr]};
    wire [FIFO_AW-1:0] tx_count = wptr - rptr;
    wire tx_full = (tx_count == DEPTH - 1);

    // ------------------------------------------------------------------ RX path
    // JTAG clock domain writes the byte and flips a toggle; the toggle is
    // synchronized into clk, where the byte is latched for the CPU.
    reg        j_toggle = 1'b0;
    reg [7:0]  j_data   = 8'd0;

    reg t_s1 = 1'b0, t_s2 = 1'b0, t_s3 = 1'b0;
    always @(posedge clk) begin
        t_s1 <= j_toggle;
        t_s2 <= t_s1;
        t_s3 <= t_s2;
    end
    wire rx_pulse = t_s2 ^ t_s3;

    assign rx_data = j_data;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)     rx_valid <= 1'b0;
        else if (rx_pulse) rx_valid <= 1'b1;
        else if (rx_clear) rx_valid <= 1'b0;
    end

    // -------------------------------------------------------- BSCANE2 register
    wire bscan_tdi, bscan_drck, bscan_shift, bscan_capture, bscan_update, bscan_tdo;

    BSCANE2 #(.JTAG_CHAIN(1)) u_bscan (
        .TDI     (bscan_tdi),
        .TDO     (bscan_tdo),
        .DRCK    (bscan_drck),
        .SHIFT   (bscan_shift),
        .CAPTURE (bscan_capture),
        .UPDATE  (bscan_update),
        .SEL     (),
        .TMS     (),
        .TCK     (),
        .RESET   (),
        .RUNTEST ()
    );

    reg [31:0] sr  = 32'd0;
    reg [3:0]  sel = 4'd0;

    wire [31:0] status_word = {
        4'h5,                      // [31:28] magic
        4'h0,                      // [27:24]
        tx_count[7:0],             // [23:16] (FIFO_AW can exceed 8)
        rx_valid,                  // [15]
        tx_full,                   // [14]
        2'b00,                     // [13:12]
        4'h0,                      // [11:8]
        head_byte                  // [7:0]
    };

    wire [31:0] reg_mux = (sel == 4'd1) ? head_word : status_word;

    always @(posedge bscan_drck) begin
        if (bscan_capture)     sr <= reg_mux;
        else if (bscan_shift)  sr <= {bscan_tdi, sr[31:1]};
    end

    always @(posedge bscan_update) begin
        sel <= sr[11:8];
        if (sr[11:8] == 4'd2) begin
            rptr <= rptr_next4;             // consume the four bytes we just read
        end else if (sr[11:8] == 4'd4) begin
            rptr <= rptr_next;              // consume a single byte (tail)
        end else if (sr[11:8] == 4'd3) begin
            j_data   <= sr[7:0];            // hand a byte to the CPU
            j_toggle <= ~j_toggle;
        end
    end

    assign bscan_tdo = sr[0];

endmodule
