// DVI-compatible video on HDMI connector. No audio packets, EDID or HDCP.
// Input reference MUST be 50 MHz; audio computation remains in sys_clk domain.
module hdmi_display #(parameter TEST_PATTERN=0,VIDEO_MODE=1,DEMO_MODE=0,AUDIO_RATE_HZ=48000,BOARD_CONTROLS=0,BOARD_AUTOTEST=0,BOARD_NETWORK=0,BOARD_POWER=0)(
 input sys_clk,rst_n,input sample_valid,input signed [15:0] sample,
 input bin_valid,input [9:0] bin_index,input [31:0] bin_power,
 input [127:0] status,
 output tmds_clk_p,tmds_clk_n,output [2:0] tmds_data_p,tmds_data_n);
 localparam FHD=VIDEO_MODE==1||VIDEO_MODE==3;
 wire pixel_clk,serial_clk,locked,pr,sr;
 video_clocks_gowin #(.VIDEO_MODE(VIDEO_MODE)) clocks(sys_clk,rst_n,serial_clk,pixel_clk,locked);
 reset_sync source_reset(sys_clk,rst_n&&locked,sr);
 // Keep reset asserted while the generated clock starts; release in pixel
 // domain only after the reference-domain lock/reset synchronizer is ready.
 reset_sync pixel_reset(pixel_clk,sr,pr);
 wire [11:0] x;wire [10:0] y;wire de,hs,vs,frame_blank;
 video_timing #(.VIDEO_MODE(VIDEO_MODE)) timing(pixel_clk,pr,x,y,de,hs,vs,frame_blank);
 // Instrument pages use native output coordinates. The legacy 1080p bars
 // retain their original 960x540 logical coordinates at 2x scale.
 wire [10:0] vx=FHD&&TEST_PATTERN?x[11:1]:x[10:0];
 wire [10:0] vy=FHD&&TEST_PATTERN?{1'b0,y[10:1]}:y;
 wire [10:0] plot_x=vx-(FHD?11'd48:11'd32);
 wire plot_active=vx>=(FHD?48:32)&&vx<(FHD?1584:VIDEO_MODE==2?1056:544);
 wire [10:0] fhd_sample_column=plot_x/11'd3;
 wire [8:0] wave_addr=plot_active?(FHD?fhd_sample_column[8:0]:VIDEO_MODE==2?plot_x[9:1]:plot_x[8:0]):9'd0;
 wire [6:0] spectrum_addr=plot_active?(FHD?fhd_sample_column[8:2]:VIDEO_MODE==2?plot_x[9:3]:plot_x[8:2]):7'd0;
 wire signed [7:0] wave_sample;wire [7:0] spectrum_height;wire snapshot_valid;
 wire [31:0] dropped_spectra;
 audio_display_cdc snapshots(sys_clk,sr,sample_valid,sample,bin_valid,bin_index,bin_power,
  pixel_clk,pr,frame_blank,wave_addr,spectrum_addr,wave_sample,spectrum_height,snapshot_valid,dropped_spectra,3'd0);
 wire status_busy,status_valid;wire [127:0] status_data;
 cdc_mailbox #(.WIDTH(128)) status_transfer(sys_clk,sr,!status_busy,status,status_busy,pixel_clk,pr,status_valid,status_data);
 reg [127:0] pending_status,active_status;
 reg signed [7:0] previous_wave_sample;reg [8:0] previous_wave_addr;
 reg [10:0] dx,dy;reg dde,dhs,dvs;
 always @(posedge pixel_clk or negedge pr)
  if(!pr)begin pending_status<=0;active_status<=0;previous_wave_sample<=0;previous_wave_addr<=0;dx<=0;dy<=0;dde<=0;dhs<=0;dvs<=0;end
  else begin
   if(status_valid)pending_status<=status_data;
   if(frame_blank)active_status<=status_valid?status_data:pending_status;
   // Match synchronous dual-port RAM read latency.
   dx<=vx;dy<=vy;dde<=de;dhs<=hs;dvs<=vs;
   // Retain the preceding sample across all repeated waveform columns.
   previous_wave_addr<=wave_addr;
   // Outside the plot, prime with sample zero after a bank exchange. This
   // avoids joining the first point to an uninitialized/previous-frame value.
   if(!plot_active||wave_addr!=previous_wave_addr)previous_wave_sample<=wave_sample;
  end
 wire [23:0] rgb;wire [9:0] blue,green,red;
 generate if(FHD&&TEST_PATTERN==0)begin:fhd
  acoustic_dashboard_fhd #(.DEMO_MODE(DEMO_MODE),.VIDEO_MODE(VIDEO_MODE)) panel(dx,dy,dde,snapshot_valid,wave_sample,previous_wave_sample,spectrum_height,active_status,rgb,pixel_clk,pr);
 end else if(VIDEO_MODE==2&&TEST_PATTERN==0)begin:chinese
  acoustic_dashboard_zh #(.DEMO_MODE(DEMO_MODE),.AUDIO_RATE_HZ(AUDIO_RATE_HZ),.BOARD_CONTROLS(BOARD_CONTROLS),.BOARD_AUTOTEST(BOARD_AUTOTEST),.BOARD_NETWORK(BOARD_NETWORK),.BOARD_POWER(BOARD_POWER)) panel(dx,dy[9:0],dde,snapshot_valid,wave_sample,previous_wave_sample,spectrum_height,active_status,rgb,pixel_clk,pr,8'sd0,8'sd0);
 end else begin:legacy
  acoustic_dashboard #(.TEST_PATTERN(TEST_PATTERN),.VIDEO_MODE(FHD?1:VIDEO_MODE),.DEMO_MODE(DEMO_MODE),.PIPELINED(TEST_PATTERN==0)) panel(dx,dy[9:0],dde,snapshot_valid,wave_sample,previous_wave_sample,spectrum_height,active_status,rgb,pixel_clk,pr);
 end endgenerate
 // Separate drawing/font lookup from TMDS running-disparity arithmetic.
 // Delay enable and sync with RGB to keep the raster aligned at the receiver.
 reg panel_de,panel_hs,panel_vs;
 always @(posedge pixel_clk or negedge pr)
  if(!pr)begin panel_de<=0;panel_hs<=0;panel_vs<=0;end
  else begin panel_de<=dde;panel_hs<=dhs;panel_vs<=dvs;end
 reg chinese_de,chinese_hs,chinese_vs,chinese_de_final,chinese_hs_final,chinese_vs_final;
 always @(posedge pixel_clk or negedge pr)
  if(!pr)begin
   chinese_de<=0;chinese_hs<=0;chinese_vs<=0;
   chinese_de_final<=0;chinese_hs_final<=0;chinese_vs_final<=0;
  end else begin
   chinese_de<=panel_de;chinese_hs<=panel_hs;chinese_vs<=panel_vs;
   chinese_de_final<=chinese_de;chinese_hs_final<=chinese_hs;chinese_vs_final<=chinese_vs;
  end
 // Chinese decode, label lookup and font read each occupy one clock.
 wire panel_output_de=VIDEO_MODE!=0?chinese_de_final:panel_de;
 wire panel_output_hs=VIDEO_MODE!=0?chinese_hs_final:panel_hs;
 wire panel_output_vs=VIDEO_MODE!=0?chinese_vs_final:panel_vs;
 reg [23:0] rgb_registered;reg de_registered,hs_registered,vs_registered;
 always @(posedge pixel_clk or negedge pr)
  if(!pr)begin rgb_registered<=0;de_registered<=0;hs_registered<=0;vs_registered<=0;end
  else begin
   rgb_registered<=rgb;
   de_registered<=TEST_PATTERN?dde:panel_output_de;
   hs_registered<=TEST_PATTERN?dhs:panel_output_hs;
   vs_registered<=TEST_PATTERN?dvs:panel_output_vs;
  end
 tmds_encoder enc_b(pixel_clk,pr,rgb_registered[7:0],de_registered,{vs_registered,hs_registered},blue);
 tmds_encoder enc_g(pixel_clk,pr,rgb_registered[15:8],de_registered,2'b00,green);
 tmds_encoder enc_r(pixel_clk,pr,rgb_registered[23:16],de_registered,2'b00,red);
 tmds_serializer_gowin tx_clk(pixel_clk,serial_clk,pr,10'b1111100000,tmds_clk_p,tmds_clk_n);
 tmds_serializer_gowin tx_b(pixel_clk,serial_clk,pr,blue,tmds_data_p[0],tmds_data_n[0]);
 tmds_serializer_gowin tx_g(pixel_clk,serial_clk,pr,green,tmds_data_p[1],tmds_data_n[1]);
 tmds_serializer_gowin tx_r(pixel_clk,serial_clk,pr,red,tmds_data_p[2],tmds_data_n[2]);
endmodule
