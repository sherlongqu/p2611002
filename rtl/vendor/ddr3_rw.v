
 module ddr3_rw (          
     input                    ui_clk,                // user clock
     input                    ui_clk_sync_rst,       // reset, active high
     input                    init_calib_complete,   // DDR3 initialisation done
     input                    app_rdy,               // MIG ready to accept a command
     input                    app_wdf_rdy,           // MIG ready to accept write data
     input                    app_rd_data_valid,     // read data valid
     input          [255:0]   app_rd_data,           // user read data
     output reg     [28:0]    app_addr,              // DDR3 address
     output                   app_en,                // MIG command enable
     output                   app_wdf_wren,          // user write data enable
     output                   app_wdf_end,           // last write beat of the burst
     output         [2:0]     app_cmd,               // MIG command: read or write
     output reg     [255:0]   app_wdf_data,          // user write data
     output reg     [1 :0]    state,                 // read/write state
     output reg     [25:0]    rd_addr_cnt,           // user read address counter
     output reg     [25:0]    wr_addr_cnt,           // user write address counter
     output reg     [25:0]    rd_cnt,                // actual read beat counter
     output reg               error_flag,            // read/write error flag
     output reg               led                    // read/write test result LED
     );
 
 //parameter define
 parameter  TEST_LENGTH = 33554432;  // 2^25
 parameter  L_TIME = 32'd5_000_0000;
 parameter  IDLE        = 2'd0;            // idle
 parameter  WRITE       = 2'd1;            // write
 parameter  WAIT        = 2'd2;            // wait between write and read
 parameter  READ        = 2'd3;            // read
 
 //reg define
 reg  [31:0]  led_cnt;    // LED counter
 
 reg   flag ;
 //wire define
 wire         error;     // read/write mismatch flag
 wire         rst_n;     // reset, active low
 
  //*****************************************************
 //**                    main code
 //***************************************************** 
 
 assign rst_n = ~ui_clk_sync_rst;
 // read data is valid and differs from what was written -> raise the error flag
assign error = (app_rd_data_valid && (rd_cnt!=app_rd_data));
 
 // in WRITE, both command and data paths must be ready; in READ only the command
 // path has to be ready. Enable the transfer accordingly.
 assign app_en = ((state == WRITE && (app_rdy && app_wdf_rdy))
                 ||(state == READ && app_rdy)) ? 1'b1:1'b0;
                 
 // in WRITE with both paths ready, assert the write enable
 assign app_wdf_wren = (state == WRITE && (app_rdy && app_wdf_rdy)) ? 1'b1:1'b0;
 
 // with a 4:1 PHY-to-controller ratio and burst length 8 the two signals coincide
 assign app_wdf_end = app_wdf_wren; 
 
 // command value 1 while reading, 0 otherwise
 assign app_cmd = (state == READ) ? 3'd1 :3'd0;  
     
 // DDR3 read/write sequencer
 always @(posedge ui_clk or negedge rst_n) begin
     if((~rst_n)||(error_flag)) begin 
         state    <= IDLE;          
         app_wdf_data <= 128'd0;     
         wr_addr_cnt  <= 26'd0;      
         rd_addr_cnt  <= 26'd0;       
         app_addr     <= 28'd0;          
     end
     else if(init_calib_complete)begin               // MIG initialisation done
         case(state)
             IDLE:begin
                 state    <= WRITE;
                 app_wdf_data <= 128'd0;   
                 wr_addr_cnt  <= 24'd0;     
                 rd_addr_cnt  <= 24'd0;       
                 app_addr     <= 28'd0;        
              end
             WRITE:begin
                 if(wr_addr_cnt == TEST_LENGTH - 1 &&(app_rdy && app_wdf_rdy))
                     state    <= WAIT;                  // reached the length -> wait
                 else if(app_rdy && app_wdf_rdy)begin   // write conditions met
                     app_wdf_data <= app_wdf_data + 1;  // increment write data
                     wr_addr_cnt  <= wr_addr_cnt + 1;   // increment write address
                     app_addr     <= app_addr + 8;      // DDR3 address += 8
                 end
                 else begin                             // otherwise hold
                     app_wdf_data <= app_wdf_data;      
                     wr_addr_cnt  <= wr_addr_cnt;
                     app_addr     <= app_addr; 
                 end
               end
             WAIT:begin                                                  
                 state   <= READ;                     // next cycle: start reading
                 rd_addr_cnt <= 24'd0;                // reset the read address
                 app_addr    <= 28'd0;                // read from address 0
               end
             READ:begin                               // read up to the test length
                 if(rd_addr_cnt == TEST_LENGTH - 1 && app_rdy)
                     state   <= IDLE;                   // done -> idle
                 else if(app_rdy)begin                  // MIG ready -> read
                     rd_addr_cnt <= rd_addr_cnt + 1'd1; // user address +1
                     app_addr    <= app_addr + 8;       // DDR3 address += 8
                 end
                 else begin                             // not ready -> hold
                     rd_addr_cnt <= rd_addr_cnt;
                     app_addr    <= app_addr; 
                 end
               end
             default:begin
                 state    <= IDLE;
                 app_wdf_data <= 128'd0;
                 wr_addr_cnt  <= 24'd0;
                 rd_addr_cnt  <= 24'd0;
                 app_addr     <= 28'd0;
             end
         endcase
     end
 end   
                         
 // count the beats actually read back
 always @(posedge ui_clk or negedge rst_n) begin
     if(~rst_n) 
         rd_cnt  <= 0;              // reset the counter                                    
     else if(app_rd_data_valid && rd_cnt == TEST_LENGTH - 1)
          rd_cnt <= 0;              // wrap after the test length
     else if (app_rd_data_valid )
         rd_cnt <= rd_cnt + 1;      // one per valid read beat
 end
 
 // latch the error condition
 always @(posedge ui_clk or negedge rst_n) begin
     if(~rst_n) 
         error_flag <= 0;
     else if(error)
         error_flag <= 1;
  end
  
 // LED indication
 always @(posedge ui_clk or negedge rst_n) begin
      if((~rst_n) || (~init_calib_complete )) begin
         led_cnt <= 0;
         led <= 1'b1;
         flag <= 0 ;
     end
     else begin
          if(error_flag||(flag==1))begin                        // read/write test failed
             led <= 1'b1;                       // LED stays off
             flag <= 1 ;
          end
          else begin                            // read/write test healthy
             led_cnt <= led_cnt + 25'd1;
             if(led_cnt == L_TIME - 1'b1) begin
             led_cnt <= 25'd0;
             led <= ~led;                      // blink
             end                    
          end
       end
 end

 
 
 
 endmodule
