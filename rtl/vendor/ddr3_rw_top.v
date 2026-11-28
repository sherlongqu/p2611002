
module ddr3_rw_top(
   input              sys_rst_n,       //复位,低有效  
   input              clk_200  ,
    // DDR3
   inout [31:0]       ddr3_dq,         //DDR3 数据
   inout [3:0]        ddr3_dqs_n,      //DDR3 dqs负
   inout [3:0]        ddr3_dqs_p,      //DDR3 dqs正       
   output [14:0]      ddr3_addr,       //DDR3 地址
   output [2:0]       ddr3_ba,         //DDR3 banck 选择
   output             ddr3_ras_n,      //DDR3 行选择
   output             ddr3_cas_n,      //DDR3 列选择
   output             ddr3_we_n,       //DDR3 读写选择
   output             ddr3_reset_n,    //DDR3 复位
   output [0:0]       ddr3_ck_p,       //DDR3 时钟正
   output [0:0]       ddr3_ck_n,       //DDR3 时钟负
   output [0:0]       ddr3_cke,        //DDR3 时钟使能
   output [0:0]       ddr3_cs_n,       //DDR3 片选
   output [3:0]       ddr3_dm,         //DDR3_dm
   output [0:0]       ddr3_odt,        //DDR3_odt
   //用户
   output             led              //错误指示信号
    );                
                      
 //wire define  
wire                 clk_330;
wire                 error_flag;
wire                  ui_clk ;             //用户时钟
wire [28:0]           app_addr;            //DDR3 地址
wire [2:0]            app_cmd;             //用户读写命令
wire                  app_en;              //MIG IP核使能
wire                  app_rdy;             //MIG IP核空闲
wire [255:0]          app_rd_data;         //用户读数据
wire                  app_rd_data_end;     //突发读当前时钟最后一个数据 
wire                  app_rd_data_valid;   //读数据有效
wire [255:0]          app_wdf_data;        //用户写数据 
wire                  app_wdf_end;         //突发写当前时钟最后一个数据 
wire [31:0]           app_wdf_mask;        //写数据屏蔽
wire                  app_wdf_rdy;         //写空闲
wire                  app_sr_active;       //保留
wire                  app_ref_ack;         //刷新请求
wire                  app_zq_ack;          //ZQ 校准请求
wire                  app_wdf_wren;        //DDR3 写使能                  
wire                  locked;              //锁相环频率稳定标志
wire                  clk_ref_i;           //DDR3参考时钟
wire                  sys_clk_i;           //MIG IP核输入时钟

wire                  ui_clk_sync_rst;     //用户复位信号
wire                  init_calib_complete; //校准完成信号
wire [25:0]           rd_cnt;              //实际读地址计数
wire [1 :0]           state;                //状态计数器
wire [25:0]           rd_addr_cnt;         //用户读地址计数器
wire [25:0]           wr_addr_cnt;         //用户写地址计数器

//*****************************************************
//**                    main code
//*****************************************************

//读写模块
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
  
//MIG IP核模块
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