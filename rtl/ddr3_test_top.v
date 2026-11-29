// DDR3 bring-up top: 50 MHz board clock -> MMCM -> 500 MHz -> MIG -> vendor RW test.
// The regenerated MIG asks for sys_clk_i = 500 MHz (Summary: Input Clock Period 1999 ps),
// its internal MMCM runs x4 /2 -> 1000 MHz VCO -> 500 MHz PHY, 125 MHz ctrl, 200 MHz ref.
//
// LEDs: led[0]=~mmcm_locked, led[1]=~init_calib_complete, led[2]=error_flag
//       (all active-high: LED on = mmcm unlocked / DDR3 not calibrated / R/W mismatch)
// Note: MIG sys_rst is ACTIVE HIGH -> driven with ~rst_n.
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

    // ---------------------------------------------------------------- clocks
    wire clk_500m;
    wire clk_200_ref;   // IDELAYCTRL reference (must be 200 MHz)
    wire mmcm_fb;
    wire mmcm_locked;

    MMCME2_BASE #(
        .BANDWIDTH          ("OPTIMIZED"),
        .CLKIN1_PERIOD      (20.0),     // 50 MHz
        .DIVCLK_DIVIDE      (1),
        .CLKFBOUT_MULT_F    (20.0),     // VCO = 1000 MHz
        .CLKOUT0_DIVIDE_F   (2.0),      // 500 MHz -> MIG sys_clk
        .CLKOUT1_DIVIDE     (5),        // 200 MHz -> MIG IDELAYCTRL ref
        .CLKOUT0_DUTY_CYCLE (0.5),
        .STARTUP_WAIT       ("FALSE")
    ) u_mmcm_500m (
        .CLKOUT0  (clk_500m),
        .CLKOUT1  (clk_200_ref),
        .CLKFBOUT (mmcm_fb),
        .CLKFBIN  (mmcm_fb),
        .CLKIN1   (clk_50m),
        .PWRDWN   (1'b0),
        .RST      (~rst_n),
        .LOCKED   (mmcm_locked)
    );

    // ------------------------------------------------------------------ MIG
    wire          ui_clk, ui_clk_sync_rst, init_calib_complete;
    wire [28:0]   app_addr;
    wire [2:0]    app_cmd;
    wire          app_en, app_rdy;
    wire [255:0]  app_wdf_data, app_rd_data;
    wire          app_wdf_end, app_wdf_wren, app_wdf_rdy;
    wire          app_rd_data_end, app_rd_data_valid;
    wire          app_sr_active, app_ref_ack, app_zq_ack;
    wire [11:0]   device_temp;
    wire [1:0]    state;
    wire [25:0]   rd_addr_cnt, wr_addr_cnt, rd_cnt;
    wire          error_flag, test_led;

    // vendor read/write self test (runs on ui_clk = 125 MHz)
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
        .device_temp         (device_temp),
                                                .sys_clk_i           (clk_500m),
        .clk_200_ref         (clk_200_ref),
        .sys_rst             (~rst_n)
    );

    // --------------------------------------------------- stress counters
    // Everything below runs on ui_clk (125 MHz = 500 MHz / 4:1).  The counters
    // only advance once calibration is done, so sampling (cycles, write
    // commands, read beats) before and after a soak gives the achieved
    // bandwidth directly:
    //     write BW = d(wr_txn_cnt)  * 32 B / (d(cyc_cnt) / F_UI)
    //     read  BW = d(rd_beat_cnt) * 32 B / (d(cyc_cnt) / F_UI)
    reg [31:0] cyc_cnt     = 32'd0;
    reg [31:0] wr_txn_cnt  = 32'd0;
    reg [31:0] rd_beat_cnt = 32'd0;

    always @(posedge ui_clk) begin
        if (ui_clk_sync_rst || !init_calib_complete) begin
            cyc_cnt     <= 32'd0;
            wr_txn_cnt  <= 32'd0;
            rd_beat_cnt <= 32'd0;
        end else begin
            cyc_cnt <= cyc_cnt + 32'd1;
            if (app_en && (app_cmd == 3'd0)) begin
                wr_txn_cnt <= wr_txn_cnt + 32'd1;
            end
            if (app_rd_data_valid) begin
                rd_beat_cnt <= rd_beat_cnt + 32'd1;
            end
        end
    end

    // --------------------------------------------- JTAG data register (USER1)
    // A single BSCANE2 (USER1, IR 0x02) exposes several 32-bit values through a
    // selector: only the first BSCANE2 answers on this device, so instead of one
    // primitive per counter the low two bits of the shifted-in word select which
    // value the NEXT capture returns (latched on UPDATE):
    //
    //     0 = status word   1 = write commands   2 = read beats   3 = ui_clk cycles
    //
    // The selector defaults to 0, so a plain 32-bit read still returns the status.
    wire bscan_tdi, bscan_drck, bscan_shift, bscan_capture, bscan_update, bscan_tdo;

    BSCANE2 #(.JTAG_CHAIN(1)) u_bscan (
        .TDI     (bscan_tdi),
        .TDO     (bscan_tdo),
        .DRCK    (bscan_drck),
        .SHIFT   (bscan_shift),
        .CAPTURE (bscan_capture),
        .UPDATE  (bscan_update),
        .SEL     (),
        .TMS     (),
        .TCK     (),
        .RESET   (),
        .RUNTEST ()
    );

    wire [31:0] status_word = {
        4'h1,                  // [31:28] magic
        2'b00,                 // [27:26]
        rd_cnt[3:0],           // [25:22]
        device_temp,           // [21:10] MIG XADC die temperature
        state,                 // [9:8]   rw state
        1'b0,                  // [7]
        app_wdf_rdy,           // [6]
        app_rdy,               // [5]
        ui_clk_sync_rst,       // [4]
        mmcm_locked,           // [3]
        test_led,              // [2]
        error_flag,            // [1]
        init_calib_complete    // [0]
    };

    reg [1:0]  reg_sel   = 2'd0;
    reg [31:0] status_sr = 32'd0;

    wire [31:0] reg_mux = (reg_sel == 2'd1) ? wr_txn_cnt  :
                          (reg_sel == 2'd2) ? rd_beat_cnt :
                          (reg_sel == 2'd3) ? cyc_cnt     : status_word;

    always @(posedge bscan_drck) begin
        if (bscan_capture)     status_sr <= reg_mux;
        else if (bscan_shift)  status_sr <= {bscan_tdi, status_sr[31:1]};
    end
    always @(posedge bscan_update) reg_sel <= status_sr[1:0];

    assign bscan_tdo = status_sr[0];

    assign led[0] = ~mmcm_locked;          // D26
    assign led[1] = ~init_calib_complete;  // C26
    assign led[2] = test_led;                // B26

endmodule
