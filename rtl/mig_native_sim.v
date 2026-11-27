// Behavioral MIG 7-Series Native UI Model for Simulation (64 KB DDR3 window)
`timescale 1ns / 1ps

module mig_native_sim #(
    parameter integer LINES = 2048 // 2048 * 32 bytes = 64 KB
) (
    input  wire         sys_clk_i,
    input  wire         sys_rst,
    output wire         ui_clk,
    output reg          ui_clk_sync_rst,
    output reg          init_calib_complete,

    input  wire [28:0]  app_addr,
    input  wire [2:0]   app_cmd,
    input  wire         app_en,
    output wire         app_rdy,
    input  wire [255:0] app_wdf_data,
    input  wire         app_wdf_end,
    input  wire         app_wdf_wren,
    input  wire [31:0]  app_wdf_mask,
    output wire         app_wdf_rdy,
    output reg  [255:0] app_rd_data,
    output reg          app_rd_data_end,
    output reg          app_rd_data_valid
);

    reg [255:0] mem [0:LINES-1];
    reg [7:0]   calib_cnt;
    integer b;

    assign ui_clk      = sys_clk_i; // 200 MHz in sim
    assign app_rdy     = init_calib_complete;
    assign app_wdf_rdy = init_calib_complete;

    wire [10:0] line_idx = app_addr[13:3];

    always @(posedge ui_clk or negedge sys_rst) begin
        if (!sys_rst) begin
            ui_clk_sync_rst     <= 1'b1;
            init_calib_complete <= 1'b0;
            calib_cnt           <= 8'd0;
            app_rd_data         <= 256'd0;
            app_rd_data_end     <= 1'b0;
            app_rd_data_valid   <= 1'b0;
        end else begin
            ui_clk_sync_rst   <= 1'b0;
            app_rd_data_valid <= 1'b0;
            app_rd_data_end   <= 1'b0;

            if (!init_calib_complete) begin
                if (calib_cnt == 8'd20)
                    init_calib_complete <= 1'b1;
                else
                    calib_cnt <= calib_cnt + 8'd1;
            end else if (app_en && app_rdy) begin
                if (app_cmd == 3'd0 && app_wdf_wren) begin
                    for (b = 0; b < 32; b = b + 1) begin
                        if (!app_wdf_mask[b])
                            mem[line_idx][b*8 +: 8] <= app_wdf_data[b*8 +: 8];
                    end
                end else if (app_cmd == 3'd1) begin
                    app_rd_data       <= mem[line_idx];
                    app_rd_data_valid <= 1'b1;
                    app_rd_data_end   <= 1'b1;
                end
            end
        end
    end

endmodule
