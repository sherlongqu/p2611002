
module ddr3_rw_top(
   input              sys_rst_n,       // reset, active low
   input              clk_200  ,
    // DDR3
   inout [31:0]       ddr3_dq,         // DDR3 data
   inout [3:0]        ddr3_dqs_n,      // DDR3 DQS negative
   inout [3:0]        ddr3_dqs_p,      // DDR3 DQS positive
   output [14:0]      ddr3_addr,       // DDR3 address
   output [2:0]       ddr3_ba,         // DDR3 bank select
   output             ddr3_ras_n,      // DDR3 row select
   output             ddr3_cas_n,      // DDR3 column select
   output             ddr3_we_n,       // DDR3 read/write select
   output             ddr3_reset_n,    // DDR3 reset
   output [0:0]       ddr3_ck_p,       // DDR3 clock positive
   output [0:0]       ddr3_ck_n,       // DDR3 clock negative
   output [0:0]       ddr3_cke,        // DDR3 clock enable
   output [0:0]       ddr3_cs_n,       // DDR3 chip select
   output [3:0]       ddr3_dm,         // DDR3 data mask
   output [0:0]       ddr3_odt,        // DDR3 on-die termination
   // user side
   output             led              // error indicator
    );
                      
 //wire define  
wire                 clk_330;
wire                 error_flag;
wire                  ui_clk ;             // user clock
wire [28:0]           app_addr;            // DDR3 address
wire [2:0]            app_cmd;             // user read/write command
wire                  app_en;              // MIG IP enable
wire                  app_rdy;             // MIG IP idle
wire [255:0]          app_rd_data;         // user read data
wire                  app_rd_data_end;     // last read beat of the burst
wire                  app_rd_data_valid;   // read data valid
wire [255:0]          app_wdf_data;        // user write data
wire                  app_wdf_end;         // last write beat of the burst
wire [31:0]           app_wdf_mask;        // write data mask
wire                  app_wdf_rdy;         // write path idle
wire                  app_sr_active;       // reserved
wire                  app_ref_ack;         // refresh acknowledge
wire                  app_zq_ack;          // ZQ calibration acknowledge
wire                  app_wdf_wren;        // DDR3 write enable
wire                  locked;              // PLL locked
wire                  clk_ref_i;           // DDR3 reference clock
wire                  sys_clk_i;           // MIG IP input clock

wire                  ui_clk_sync_rst;     // user reset
wire                  init_calib_complete; // calibration done
wire [25:0]           rd_cnt;              // actual read address counter
wire [1 :0]           state;               // state counter
wire [25:0]           rd_addr_cnt;         // user read address counter
wire [25:0]           wr_addr_cnt;         // user write address counter

//*****************************************************
//**                    main code
//*****************************************************

// read/write block
 ddr3_rw u_ddr3_rw(
    .ui_clk               (ui_clk),                
    .ui_clk_sync_rst      (ui_clk_sync_rst),       
    .init_calib_complete  (init_calib_complete),
    .app_rdy              (app_rdy),
    .app_wdf_rdy          (app_wdf_rdy),
    .app_rd_data_valid    (app_rd_data_valid),
    .app_rd_data          (app_rd_data),
    
    .app_addr             (app_addr),
    .app_en               (app_en),
    .app_wdf_wren         (app_wdf_wren),
    .app_wdf_end          (app_wdf_end),
    .app_cmd              (app_cmd),
    .app_wdf_data         (app_wdf_data),
    .state                (state),
    .rd_addr_cnt          (rd_addr_cnt),
    .wr_addr_cnt          (wr_addr_cnt),
    .rd_cnt               (rd_cnt),
    
    .error_flag           (error_flag),
    .led                  (led)
    );
  
// MIG IP instance
mig_7series_0 umig_7series_0 (
    // Memory interface ports
    .ddr3_addr                      (ddr3_addr),   
    .ddr3_ba                        (ddr3_ba),     
    .ddr3_cas_n                     (ddr3_cas_n),  
    .ddr3_ck_n                      (ddr3_ck_n),   
    .ddr3_ck_p                      (ddr3_ck_p),   
    .ddr3_cke                       (ddr3_cke),    
    .ddr3_ras_n                     (ddr3_ras_n),  
    .ddr3_reset_n                   (ddr3_reset_n),
    .ddr3_we_n                      (ddr3_we_n),   
    .ddr3_dq                        (ddr3_dq),     
    .ddr3_dqs_n                     (ddr3_dqs_n),  
    .ddr3_dqs_p                     (ddr3_dqs_p),  
    .init_calib_complete            (init_calib_complete),              
	.ddr3_cs_n                      (ddr3_cs_n),   
    .ddr3_dm                        (ddr3_dm),     
    .ddr3_odt                       (ddr3_odt),    
    // Application interface ports
    .app_addr                       (app_addr),    
    .app_cmd                        (app_cmd),     
    .app_en                         (app_en),      
    .app_wdf_data                   (app_wdf_data),
    .app_wdf_end                    (app_wdf_end), 
    .app_wdf_wren                   (app_wdf_wren),
    .app_rd_data                    (app_rd_data), 
    .app_rd_data_end                (app_rd_data_end),  
                                                   
    .app_rd_data_valid              (app_rd_data_valid),  
                                                    
    .app_rdy                        (app_rdy),      
    .app_wdf_rdy                    (app_wdf_rdy),  
    .app_sr_req                     (0),            
    .app_ref_req                    (0),            
    .app_zq_req                     (0),            
    .app_sr_active                  (app_sr_active),
    .app_ref_ack                    (app_ref_ack),  
    .app_zq_ack                     (app_zq_ack),   
    .ui_clk                         (ui_clk),       
    .ui_clk_sync_rst                (ui_clk_sync_rst), 
                                                    
    .app_wdf_mask                   (0),        
    // System Clock Ports
    .sys_clk_i                      (clk_200),
    .sys_rst                        (sys_rst_n)     
    );






endmodule
