`timescale 1ns / 1ps

module tb_soc;
    reg  clk_50m = 1'b0;
    reg  rst_n   = 1'b0;
    reg  uart_rx = 1'b1;
    wire uart_tx;
    wire [3:0] led;

    // 50 MHz clock (20 ns period)
    always #10 clk_50m = ~clk_50m;

    soc_top #(
        .CLK_FREQ  (50_000_000),
        .BAUD_RATE (115200),
        .INIT_FILE ("fw/firmware.hex")
    ) dut (
        .clk_50m (clk_50m),
        .rst_n   (rst_n),
        .uart_rx (uart_rx),
        .uart_tx (uart_tx),
        .led     (led)
    );

    // Simple UART TX monitor (8N1 @ 115200 baud, ~8680 ns/bit)
    localparam integer BIT_NS = 1_000_000_000 / 115200;
    reg [7:0] rx_byte;
    integer b;

    initial begin
        #200;
        rst_n = 1'b1;
        #2_500_000;
        $display("\n[TB] LED=0x%h, simulation finished.", led);
        $finish;
    end

    always @(negedge uart_tx) begin
        if (rst_n) begin
            #(BIT_NS + BIT_NS / 2);
            for (b = 0; b < 8; b = b + 1) begin
                rx_byte[b] = uart_tx;
                #(BIT_NS);
            end
            $write("%c", rx_byte);
        end
    end
endmodule
