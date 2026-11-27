// Top-level RV32I SoC for Xilinx Kintex-7 XC7K325T-2FFG676
// Memory Map:
//   0x0000_0000 - 0x0000_FFFF : 64 KB Block RAM (Code & Data)
//   0x1000_0000               : UART_DATA   (W: TX byte, R: [7:0] RX byte, [8] RX valid)
//   0x1000_0004               : UART_STATUS (R: [0] TX busy, [1] RX valid)
//   0x1000_0010               : GPIO_LED    (R/W: [3:0] LEDs)
`timescale 1ns / 1ps

module soc_top #(
    parameter integer CLK_FREQ  = 50_000_000,
    parameter integer BAUD_RATE = 115200,
    parameter         INIT_FILE = "fw/firmware.hex"
) (
    input  wire       clk_50m,
    input  wire       rst_n,
    input  wire       uart_rx,
    output wire       uart_tx,
    output reg  [3:0] led
);

    // 2-stage reset synchronizer
    reg rst_sync1, rst_sync2;
    always @(posedge clk_50m or negedge rst_n) begin
        if (!rst_n) begin
            rst_sync1 <= 1'b0;
            rst_sync2 <= 1'b0;
        end else begin
            rst_sync1 <= 1'b1;
            rst_sync2 <= rst_sync1;
        end
    end
    wire sys_rst_n = rst_sync2;

    // CPU bus signals
    wire [31:0] mem_addr;
    wire [31:0] mem_wdata;
    wire [3:0]  mem_wstrb;
    wire        mem_rstrb;
    reg  [31:0] mem_rdata;
    reg         mem_ready;
    wire        cpu_trap;

    // Address decode
    wire sel_bram = (mem_addr[31:16] == 16'h0000);
    wire sel_mmio = (mem_addr[31:16] == 16'h1000);
    wire bus_req  = mem_rstrb || (|mem_wstrb);

    // Block RAM
    wire [31:0] bram_rdata;
    reg         bram_ready;

    bram #(
        .WORDS     (16384),
        .INIT_FILE (INIT_FILE)
    ) u_bram (
        .clk   (clk_50m),
        .en    (sel_bram && bus_req && !bram_ready),
        .wstrb (sel_bram ? mem_wstrb : 4'b0000),
        .addr  (mem_addr[15:2]),
        .wdata (mem_wdata),
        .rdata (bram_rdata)
    );

    // UART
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
        .clk      (clk_50m),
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
        .clk      (clk_50m),
        .rst_n    (sys_rst_n),
        .rx       (uart_rx),
        .rx_clear (uart_rx_clear),
        .rx_data  (uart_rx_data),
        .rx_valid (uart_rx_valid)
    );

    // Bus & MMIO control
    reg mmio_ready;
    reg [31:0] mmio_rdata;

    always @(posedge clk_50m) begin
        if (!sys_rst_n) begin
            bram_ready    <= 1'b0;
            mmio_ready    <= 1'b0;
            mmio_rdata    <= 32'd0;
            uart_tx_start <= 1'b0;
            uart_tx_data  <= 8'd0;
            uart_rx_clear <= 1'b0;
            led           <= 4'b0001;
        end else begin
            uart_tx_start <= 1'b0;
            uart_rx_clear <= 1'b0;

            bram_ready <= sel_bram && bus_req && !bram_ready;

            if (sel_mmio && bus_req && !mmio_ready) begin
                mmio_ready <= 1'b1;
                case (mem_addr[7:0])
                    8'h00: begin // UART_DATA
                        if (|mem_wstrb) begin
                            uart_tx_data  <= mem_wdata[7:0];
                            uart_tx_start <= 1'b1;
                        end else begin
                            mmio_rdata    <= {23'd0, uart_rx_valid, uart_rx_data};
                            uart_rx_clear <= 1'b1;
                        end
                    end
                    8'h04: begin // UART_STATUS
                        mmio_rdata <= {30'd0, uart_rx_valid, uart_tx_busy};
                    end
                    8'h10: begin // GPIO_LED
                        if (|mem_wstrb)
                            led <= mem_wdata[3:0];
                        mmio_rdata <= {28'd0, led};
                    end
                    default: mmio_rdata <= 32'd0;
                endcase
            end else begin
                mmio_ready <= 1'b0;
            end
        end
    end

    always @(*) begin
        if (sel_bram) begin
            mem_rdata = bram_rdata;
            mem_ready = bram_ready;
        end else if (sel_mmio) begin
            mem_rdata = mmio_rdata;
            mem_ready = mmio_ready;
        end else begin
            mem_rdata = 32'd0;
            mem_ready = bus_req;
        end
    end

    rv32i_core #(
        .RESET_ADDR (32'h0000_0000)
    ) u_cpu (
        .clk       (clk_50m),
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
