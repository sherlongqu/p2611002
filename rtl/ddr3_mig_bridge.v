// CPU Bus <-> Xilinx MIG 7-Series Native UI Bridge (with CDC)
// Matches mig_7series_0 Native UI: 256-bit data (4:1 ratio, BL8), 29-bit app_addr
`timescale 1ns / 1ps

module ddr3_mig_bridge (
    // CPU clock domain
    input  wire         clk_sys,
    input  wire         rst_sys_n,
    input  wire         req_valid,
    input  wire [29:0]  req_addr,     // 1 GB byte address
    input  wire [31:0]  req_wdata,
    input  wire [3:0]   req_wstrb,
    output reg  [31:0]  rsp_rdata,
    output reg          rsp_ready,

    // MIG ui_clk domain
    input  wire         ui_clk,
    input  wire         ui_clk_sync_rst,
    input  wire         init_calib_complete,
    output reg  [28:0]  app_addr,
    output reg  [2:0]   app_cmd,
    output reg          app_en,
    input  wire         app_rdy,
    output reg  [255:0] app_wdf_data,
    output wire         app_wdf_end,
    output reg          app_wdf_wren,
    output reg  [31:0]  app_wdf_mask,
    input  wire         app_wdf_rdy,
    input  wire [255:0] app_rd_data,
    input  wire         app_rd_data_end,
    input  wire         app_rd_data_valid
);

    // -------------------------------------------------------------------------
    // CPU domain: latch request and toggle CDC handshake
    // -------------------------------------------------------------------------
    reg        cpu_busy;
    reg        req_toggle;
    reg [29:0] lat_addr;
    reg [31:0] lat_wdata;
    reg [3:0]  lat_wstrb;

    reg ack_sync1, ack_sync2, ack_prev;
    reg ack_toggle;
    reg [31:0] ui_rdata;

    always @(posedge clk_sys) begin
        if (!rst_sys_n) begin
            cpu_busy   <= 1'b0;
            req_toggle <= 1'b0;
            lat_addr   <= 30'd0;
            lat_wdata  <= 32'd0;
            lat_wstrb  <= 4'd0;
            ack_sync1  <= 1'b0;
            ack_sync2  <= 1'b0;
            ack_prev   <= 1'b0;
            rsp_rdata  <= 32'd0;
            rsp_ready  <= 1'b0;
        end else begin
            ack_sync1 <= ack_toggle;
            ack_sync2 <= ack_sync1;
            ack_prev  <= ack_sync2;
            rsp_ready <= 1'b0;

            if (!cpu_busy && req_valid && !rsp_ready) begin
                cpu_busy   <= 1'b1;
                lat_addr   <= req_addr;
                lat_wdata  <= req_wdata;
                lat_wstrb  <= req_wstrb;
                req_toggle <= ~req_toggle;
            end else if (cpu_busy && (ack_sync2 != ack_prev)) begin
                cpu_busy  <= 1'b0;
                rsp_rdata <= ui_rdata;
                rsp_ready <= 1'b1;
            end
        end
    end

    // -------------------------------------------------------------------------
    // MIG ui_clk domain: execute Native UI read/write
    // -------------------------------------------------------------------------
    localparam [1:0] U_IDLE    = 2'd0,
                     U_WR_ISSUE = 2'd1,
                     U_RD_ISSUE = 2'd2,
                     U_RD_WAIT  = 2'd3;

    reg [1:0] u_state;
    reg req_sync1, req_sync2, req_prev;
    wire [2:0] word_sel = lat_addr[4:2];

    assign app_wdf_end = app_wdf_wren;

    always @(posedge ui_clk) begin
        if (ui_clk_sync_rst) begin
            u_state      <= U_IDLE;
            req_sync1    <= 1'b0;
            req_sync2    <= 1'b0;
            req_prev     <= 1'b0;
            ack_toggle   <= 1'b0;
            ui_rdata     <= 32'd0;
            app_addr     <= 29'd0;
            app_cmd      <= 3'd0;
            app_en       <= 1'b0;
            app_wdf_data <= 256'd0;
            app_wdf_wren <= 1'b0;
            app_wdf_mask <= 32'hFFFF_FFFF;
        end else begin
            req_sync1 <= req_toggle;
            req_sync2 <= req_sync1;
            req_prev  <= req_sync2;

            case (u_state)
                U_IDLE: begin
                    app_en       <= 1'b0;
                    app_wdf_wren <= 1'b0;
                    if (req_sync2 != req_prev) begin
                        if (!init_calib_complete) begin
                            // Return 0 immediately if DDR3 calibration is not complete
                            ui_rdata   <= 32'd0;
                            ack_toggle <= ~ack_toggle;
                        end else begin
                            // 256-bit burst aligned (8 words = 32 bytes)
                            app_addr <= {1'b0, lat_addr[29:5], 3'b000};
                            if (|lat_wstrb) begin
                                app_cmd      <= 3'd0; // WRITE
                                app_wdf_data <= {8{lat_wdata}};
                                app_wdf_mask <= ~( ({28'd0, lat_wstrb}) << (word_sel * 4) );
                                u_state      <= U_WR_ISSUE;
                            end else begin
                                app_cmd <= 3'd1; // READ
                                u_state <= U_RD_ISSUE;
                            end
                        end
                    end
                end

                U_WR_ISSUE: begin
                    if (app_rdy && app_wdf_rdy) begin
                        app_en       <= 1'b1;
                        app_wdf_wren <= 1'b1;
                        ack_toggle   <= ~ack_toggle;
                        u_state      <= U_IDLE;
                    end else begin
                        app_en       <= 1'b0;
                        app_wdf_wren <= 1'b0;
                    end
                end

                U_RD_ISSUE: begin
                    if (app_rdy) begin
                        app_en  <= 1'b1;
                        u_state <= U_RD_WAIT;
                    end else begin
                        app_en <= 1'b0;
                    end
                end

                U_RD_WAIT: begin
                    app_en <= 1'b0;
                    if (app_rd_data_valid) begin
                        ui_rdata   <= app_rd_data[word_sel * 32 +: 32];
                        ack_toggle <= ~ack_toggle;
                        u_state    <= U_IDLE;
                    end
                end
            endcase
        end
    end

endmodule
