// RISC-V Core Local Interruptor (CLINT)
// Memory Map (Base 0x0200_0000):
//   0x0000 : msip        (hart 0 software interrupt)
//   0x4000 : mtimecmp_lo (hart 0 timer compare low 32-bit)
//   0x4004 : mtimecmp_hi (hart 0 timer compare high 32-bit)
//   0xBFF8 : mtime_lo    (64-bit real-time counter low)
//   0xBFFC : mtime_hi    (64-bit real-time counter high)
`timescale 1ns / 1ps

module clint #(
    parameter integer TIMER_DIV = 50 // 50 MHz / 50 = 1 MHz mtime tick
) (
    input  wire        clk,
    input  wire        rst_n,

    input  wire        mmio_req,
    input  wire [15:0] mmio_addr,
    input  wire [31:0] mmio_wdata,
    input  wire [3:0]  mmio_wstrb,
    output reg  [31:0] mmio_rdata,
    output reg         mmio_ready,

    output reg         msip_irq,
    output wire        mtip_irq
);

    reg [7:0]  div_cnt;
    reg [63:0] mtime;
    reg [63:0] mtimecmp;

    assign mtip_irq = (mtime >= mtimecmp);

    always @(posedge clk) begin
        if (!rst_n) begin
            div_cnt    <= 8'd0;
            mtime      <= 64'd0;
            mtimecmp   <= 64'hFFFF_FFFF_FFFF_FFFF;
            msip_irq   <= 1'b0;
            mmio_ready <= 1'b0;
            mmio_rdata <= 32'd0;
        end else begin
            if (div_cnt == TIMER_DIV - 1) begin
                div_cnt <= 8'd0;
                mtime   <= mtime + 64'd1;
            end else begin
                div_cnt <= div_cnt + 8'd1;
            end

            mmio_ready <= 1'b0;
            if (mmio_req && !mmio_ready) begin
                mmio_ready <= 1'b1;
                case (mmio_addr)
                    16'h0000: begin
                        if (|mmio_wstrb) msip_irq <= mmio_wdata[0];
                        mmio_rdata <= {31'd0, msip_irq};
                    end
                    16'h4000: begin
                        if (|mmio_wstrb) mtimecmp[31:0] <= mmio_wdata;
                        mmio_rdata <= mtimecmp[31:0];
                    end
                    16'h4004: begin
                        if (|mmio_wstrb) mtimecmp[63:32] <= mmio_wdata;
                        mmio_rdata <= mtimecmp[63:32];
                    end
                    16'hBFF8: mmio_rdata <= mtime[31:0];
                    16'hBFFC: mmio_rdata <= mtime[63:32];
                    default:  mmio_rdata <= 32'd0;
                endcase
            end
        end
    end

endmodule
