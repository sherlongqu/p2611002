// Standalone Testbench for usb_ctrl + usb_fs_phy
`timescale 1ns / 1ps

module tb_usb;
    reg clk_sys = 1'b0;
    reg clk_48m = 1'b0;
    reg rst_n   = 1'b0;

    always #10     clk_sys = ~clk_sys;
    always #10.417 clk_48m = ~clk_48m;

    reg         mmio_req = 1'b0;
    reg  [11:0] mmio_addr = 12'd0;
    reg  [31:0] mmio_wdata = 32'd0;
    reg  [3:0]  mmio_wstrb = 4'd0;
    wire [31:0] mmio_rdata;
    wire        mmio_ready;
    tri         usb_dp, usb_dm;
    wire        usb_pullup;

    // Idle pull-up on D+ when not driven
    pullup(usb_dp);
    pulldown(usb_dm);

    usb_ctrl u_usb (
        .clk_sys    (clk_sys),
        .rst_sys_n  (rst_n),
        .clk_48m    (clk_48m),
        .mmio_req   (mmio_req),
        .mmio_addr  (mmio_addr),
        .mmio_wdata (mmio_wdata),
        .mmio_wstrb (mmio_wstrb),
        .mmio_rdata (mmio_rdata),
        .mmio_ready (mmio_ready),
        .usb_dp     (usb_dp),
        .usb_dm     (usb_dm),
        .usb_pullup (usb_pullup)
    );

    task mmio_write(input [11:0] addr, input [31:0] data);
        begin
            @(posedge clk_sys);
            mmio_req   <= 1'b1;
            mmio_addr  <= addr;
            mmio_wdata <= data;
            mmio_wstrb <= 4'hF;
            @(posedge clk_sys);
            while (!mmio_ready) @(posedge clk_sys);
            mmio_req   <= 1'b0;
            mmio_wstrb <= 4'h0;
        end
    endtask

    task mmio_read(input [11:0] addr, output [31:0] data);
        begin
            @(posedge clk_sys);
            mmio_req   <= 1'b1;
            mmio_addr  <= addr;
            mmio_wstrb <= 4'h0;
            @(posedge clk_sys);
            while (!mmio_ready) @(posedge clk_sys);
            data = mmio_rdata;
            mmio_req <= 1'b0;
        end
    endtask

    reg [31:0] st;
    initial begin
        #100;
        rst_n = 1'b1;
        #100;
        mmio_write(12'h000, 32'h4);        // pullup_en=1
        mmio_write(12'h800, 32'h000000D2); // PID_ACK
        mmio_write(12'h008, 32'd1);        // len=1
        mmio_write(12'h000, 32'h5);        // tx_start=1, pullup_en=1

        repeat (200) begin
            mmio_read(12'h004, st);
            if (!st[0]) begin
                $display("[USB_TB] TX complete! pullup=%b, line_j=%b", usb_pullup, st[3]);
                $finish;
            end
        end
        $display("[USB_TB] TIMEOUT!");
        $finish;
    end
endmodule
