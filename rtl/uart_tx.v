// 8N1 UART Transmitter
`timescale 1ns / 1ps

module uart_tx #(
    parameter integer CLK_FREQ  = 50_000_000,
    parameter integer BAUD_RATE = 115200
) (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       tx_start,
    input  wire [7:0] tx_data,
    output reg        tx,
    output wire       tx_busy
);

    localparam integer DIVISOR = CLK_FREQ / BAUD_RATE;

    reg [15:0] clk_cnt;
    reg [3:0]  bit_idx;
    reg [9:0]  shift_reg;
    reg        active;

    assign tx_busy = active;

    always @(posedge clk) begin
        if (!rst_n) begin
            tx        <= 1'b1;
            active    <= 1'b0;
            clk_cnt   <= 16'd0;
            bit_idx   <= 4'd0;
            shift_reg <= 10'h3FF;
        end else if (!active) begin
            tx <= 1'b1;
            if (tx_start) begin
                shift_reg <= {1'b1, tx_data, 1'b0}; // stop, data[7:0], start
                active    <= 1'b1;
                clk_cnt   <= 16'd0;
                bit_idx   <= 4'd0;
            end
        end else begin
            tx <= shift_reg[0];
            if (clk_cnt == DIVISOR - 1) begin
                clk_cnt   <= 16'd0;
                shift_reg <= {1'b1, shift_reg[9:1]};
                if (bit_idx == 4'd9)
                    active <= 1'b0;
                else
                    bit_idx <= bit_idx + 4'd1;
            end else begin
                clk_cnt <= clk_cnt + 16'd1;
            end
        end
    end

endmodule
