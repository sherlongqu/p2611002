// Minimal RISC-V Platform-Level Interrupt Controller (PLIC)
// Supports 4 external IRQ sources (1: UART, 2: ETH, 3: USB, 4: Reserved)
// Base 0x0C00_0000:
//   0x000004..0x000010 : priority[1..4]
//   0x001000           : pending bits [4:1]
//   0x002000           : enable bits [4:1] (context 0)
//   0x200000           : threshold (context 0)
//   0x200004           : claim / complete (context 0)
`timescale 1ns / 1ps

module plic (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [4:1]  irq_sources,

    input  wire        mmio_req,
    input  wire [23:0] mmio_addr,
    input  wire [31:0] mmio_wdata,
    input  wire [3:0]  mmio_wstrb,
    output reg  [31:0] mmio_rdata,
    output reg         mmio_ready,

    output wire        ext_irq
);

    reg [2:0] priority_reg [1:4];
    reg [4:1] enable_reg;
    reg [2:0] threshold_reg;
    reg [4:1] claimed_reg;

    wire [4:1] pending_masked = irq_sources & enable_reg & ~claimed_reg;

    reg [2:0] best_id;
    always @(*) begin
        best_id = 3'd0;
        if (pending_masked[1] && priority_reg[1] > threshold_reg) best_id = 3'd1;
        else if (pending_masked[2] && priority_reg[2] > threshold_reg) best_id = 3'd2;
        else if (pending_masked[3] && priority_reg[3] > threshold_reg) best_id = 3'd3;
        else if (pending_masked[4] && priority_reg[4] > threshold_reg) best_id = 3'd4;
    end

    assign ext_irq = (best_id != 3'd0);

    integer i;
    always @(posedge clk) begin
        if (!rst_n) begin
            for (i = 1; i <= 4; i = i + 1)
                priority_reg[i] <= 3'd1;
            enable_reg    <= 4'd0;
            threshold_reg <= 3'd0;
            claimed_reg   <= 4'd0;
            mmio_ready    <= 1'b0;
            mmio_rdata    <= 32'd0;
        end else begin
            mmio_ready <= 1'b0;
            if (mmio_req && !mmio_ready) begin
                mmio_ready <= 1'b1;
                case (mmio_addr)
                    24'h000004: begin
                        if (|mmio_wstrb) priority_reg[1] <= mmio_wdata[2:0];
                        mmio_rdata <= {29'd0, priority_reg[1]};
                    end
                    24'h000008: begin
                        if (|mmio_wstrb) priority_reg[2] <= mmio_wdata[2:0];
                        mmio_rdata <= {29'd0, priority_reg[2]};
                    end
                    24'h00000C: begin
                        if (|mmio_wstrb) priority_reg[3] <= mmio_wdata[2:0];
                        mmio_rdata <= {29'd0, priority_reg[3]};
                    end
                    24'h000010: begin
                        if (|mmio_wstrb) priority_reg[4] <= mmio_wdata[2:0];
                        mmio_rdata <= {29'd0, priority_reg[4]};
                    end
                    24'h001000: mmio_rdata <= {27'd0, irq_sources, 1'b0};
                    24'h002000: begin
                        if (|mmio_wstrb) enable_reg <= mmio_wdata[4:1];
                        mmio_rdata <= {27'd0, enable_reg, 1'b0};
                    end
                    24'h200000: begin
                        if (|mmio_wstrb) threshold_reg <= mmio_wdata[2:0];
                        mmio_rdata <= {29'd0, threshold_reg};
                    end
                    24'h200004: begin
                        if (|mmio_wstrb) begin
                            if (mmio_wdata[2:0] >= 3'd1 && mmio_wdata[2:0] <= 3'd4)
                                claimed_reg[mmio_wdata[2:0]] <= 1'b0;
                        end else begin
                            mmio_rdata <= {29'd0, best_id};
                            if (best_id != 3'd0)
                                claimed_reg[best_id] <= 1'b1;
                        end
                    end
                    default: mmio_rdata <= 32'd0;
                endcase
            end
        end
    end

endmodule
