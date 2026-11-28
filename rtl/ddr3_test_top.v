// DDR3 bring-up top: 50 MHz board clock -> 200 MHz -> MIG -> vendor RW test.
// LEDs: led[0]=~init_calib_complete, led[1]=error_flag, led[2]=vendor test result.
// Note: MIG sys_rst is ACTIVE HIGH, so it is driven with ~rst_n.
`timescale 1ns / 1ps

module ddr3_test_top (
    input  wire        clk_50m,
    input  wire        rst_n,
    output wire [2:0]  led,
    inout  wire [31:0] ddr3_dq,
    inout  wire [3:0]  ddr3_dqs_n,
    inout  wire [3:0]  ddr3_dqs_p,
    output wire [14:0] ddr3_addr,
    output wire [2:0]  ddr3_ba,
    output wire        ddr3_ras_n,
    output wire        ddr3_cas_n,
    output wire        ddr3_we_n,
    output wire        ddr3_reset_n,
    output wire [0:0]  ddr3_ck_p,
    output wire [0:0]  ddr3_ck_n,
    output wire [0:0]  ddr3_cke,
    output wire [0:0]  ddr3_cs_n,
    output wire [3:0]  ddr3_dm,
    output wire [0:0]  ddr3_odt
);

    wire clk_sys, clk_48m, clk_125m, clk_125m_90, clk_200m, locked;
    clk_gen u_clk_gen (
        .clk_50m    (clk_50m),
        .rst_n      (rst_n),
        .clk_sys    (clk_sys),
        .clk_48m    (clk_48m),
        .clk_125m   (clk_125m),
        .clk_125m_90(clk_125m_90),
        .clk_200m   (clk_200m),
        .locked     (locked)
    );

    wire          ui_clk, ui_clk_sync_rst, init_calib_complete;
    wire [28:0]   app_addr;
    wire [2:0]    app_cmd;
    wire          app_en, app_rdy;
    wire [255:0]  app_wdf_data, app_rd_data;
    wire          app_wdf_end, app_wdf_wren, app_wdf_rdy;
    wire          app_rd_data_end, app_rd_data_valid;
    wire          app_sr_active, app_ref_ack, app_zq_ack;
    wire [1:0]    state;
    wire [25:0]   rd_addr_cnt, wr_addr_cnt, rd_cnt;
    wire          error_flag, test_led;

    ddr3_rw u_ddr3_rw (
        .ui_clk              (ui_clk),
        .ui_clk_sync_rst     (ui_clk_sync_rst),
        .init_calib_complete (init_calib_complete),
        .app_rdy             (app_rdy),
        .app_wdf_rdy         (app_wdf_rdy),
        .app_rd_data_valid   (app_rd_data_valid),
        .app_rd_data         (app_rd_data),
        .app_addr            (app_addr),
        .app_en              (app_en),
        .app_wdf_wren        (app_wdf_wren),
        .app_wdf_end         (app_wdf_end),
        .app_cmd             (app_cmd),
        .app_wdf_data        (app_wdf_data),
        .state               (state),
        .rd_addr_cnt         (rd_addr_cnt),
        .wr_addr_cnt         (wr_addr_cnt),
        .rd_cnt              (rd_cnt),
        .error_flag          (error_flag),
        .led                 (test_led)
    );

    mig_7series_0 u_mig_7series_0 (
        .ddr3_addr           (ddr3_addr),
        .ddr3_ba             (ddr3_ba),
        .ddr3_cas_n          (ddr3_cas_n),
        .ddr3_ck_n           (ddr3_ck_n),
        .ddr3_ck_p           (ddr3_ck_p),
        .ddr3_cke            (ddr3_cke),
        .ddr3_ras_n          (ddr3_ras_n),
        .ddr3_reset_n        (ddr3_reset_n),
        .ddr3_we_n           (ddr3_we_n),
        .ddr3_dq             (ddr3_dq),
        .ddr3_dqs_n          (ddr3_dqs_n),
        .ddr3_dqs_p          (ddr3_dqs_p),
        .ddr3_cs_n           (ddr3_cs_n),
        .ddr3_dm             (ddr3_dm),
        .ddr3_odt            (ddr3_odt),
        .init_calib_complete (init_calib_complete),
        .app_addr            (app_addr),
        .app_cmd             (app_cmd),
        .app_en              (app_en),
        .app_wdf_data        (app_wdf_data),
        .app_wdf_end         (app_wdf_end),
        .app_wdf_wren        (app_wdf_wren),
        .app_rd_data         (app_rd_data),
        .app_rd_data_end     (app_rd_data_end),
        .app_rd_data_valid   (app_rd_data_valid),
        .app_rdy             (app_rdy),
        .app_wdf_rdy         (app_wdf_rdy),
        .app_sr_req          (1'b0),
        .app_ref_req         (1'b0),
        .app_zq_req          (1'b0),
        .app_sr_active       (app_sr_active),
        .app_ref_ack         (app_ref_ack),
        .app_zq_ack          (app_zq_ack),
        .ui_clk              (ui_clk),
        .ui_clk_sync_rst     (ui_clk_sync_rst),
        .app_wdf_mask        (32'd0),
        .sys_clk_i           (clk_200m),
        .sys_rst             (~rst_n)
    );

    assign led[0] = ~init_calib_complete;  // D26: on = DDR3 not calibrated yet
    assign led[1] = error_flag;            // C26: on = read/write mismatch
    assign led[2] = test_led;              // B26: vendor test result indicator

endmodule
