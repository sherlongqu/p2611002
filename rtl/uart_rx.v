// 8N1 UART Receiver
`timescale 1ns / 1ps

module uart_rx #(
    parameter integer CLK_FREQ  = 50_000_000,
    parameter integer BAUD_RATE = 115200
) (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       rx,
    input  wire       rx_clear,
    output reg  [7:0] rx_data,
    output reg        rx_valid
);

    localparam integer DIVISOR      = CLK_FREQ / BAUD_RATE;
    localparam integer HALF_DIVISOR = DIVISOR / 2;

    reg        rx_sync1, rx_sync2;
    reg [15:0] clk_cnt;
    reg [3:0]  bit_idx;
    reg [7:0]  shift_reg;
    reg        active;

    always @(posedge clk) begin
        if (!rst_n) begin
            rx_sync1 <= 1'b1;
            rx_sync2 <= 1'b1;
        end else begin
            rx_sync1 <= rx;
            rx_sync2 <= rx_sync1;
        end
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            active    <= 1'b0;
            clk_cnt   <= 16'd0;
            bit_idx   <= 4'd0;
            shift_reg <= 8'd0;
            rx_data   <= 8'd0;
            rx_valid  <= 1'b0;
        end else begin
            if (rx_clear)
                rx_valid <= 1'b0;

            if (!active) begin
                if (!rx_sync2) begin
                    active  <= 1'b1;
                    clk_cnt <= 16'd0;
                    bit_idx <= 4'd0;
                end
            end else begin
                if (bit_idx == 4'd0) begin
                    if (clk_cnt == HALF_DIVISOR) begin
                        if (!rx_sync2) begin
                            clk_cnt <= 16'd0;
                            bit_idx <= 4'd1;
                        end else begin
                            active <= 1'b0;
                        end
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                end else if (clk_cnt == DIVISOR - 1) begin
                    clk_cnt <= 16'd0;
                    if (bit_idx <= 4'd8) begin
                        shift_reg <= {rx_sync2, shift_reg[7:1]};
                        bit_idx   <= bit_idx + 4'd1;
                    end else begin
                        if (rx_sync2) begin
                            rx_data  <= shift_reg;
                            rx_valid <= 1'b1;
                        end
                        active <= 1'b0;
                    end
                end else begin
                    clk_cnt <= clk_cnt + 16'd1;
                end
            end
        end
    end

endmodule
