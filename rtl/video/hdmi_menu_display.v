// DVI-compatible video on HDMI connector. No audio packets, EDID or HDCP.
// Input reference MUST be 50 MHz; audio computation remains in sys_clk domain.
module hdmi_menu_display #(parameter TEST_PATTERN=0,VIDEO_MODE=1,DEMO_MODE=0,AUDIO_RATE_HZ=48000,BOARD_CONTROLS=0,BOARD_AUTOTEST=0,BOARD_NETWORK=0,BOARD_POWER=0,WAVE_SAMPLES_PER_POINT=48,SMOOTH_SPECTRUM=0,HOLD_CONTROL=0,parameter [31:0] LOCAL_IP=32'hc0a80ae6,parameter SPECTRUM_RANGE_CONTROL=0)(
 input sys_clk,rst_n,input sample_valid,input signed [15:0] sample,
 input bin_valid,input [9:0] bin_index,input [31:0] bin_power,
 input [127:0] status,input [15:0] menu_state,
  output tmds_clk_p,tmds_clk_n,output [2:0] tmds_data_p,tmds_data_n,
  input [127:0] audio_health,input [2:0] wave_period_select,input wave_hold,
  input [15:0] spectrum_min_hz,spectrum_max_hz);
 // Q8 position in the existing 128-band log RAM. This uses the same
 // piecewise log2 approximation as spectrum_log_smoother (Fs/1024=47.684 Hz).
 // Only the display viewport moves; FFT capture and audio remain full-band.
 function [12:0] spectrum_normalize;
  input [16:0] bin_q8;
  integer i;
  reg [4:0] exponent;
  reg [24:0] normalized;
  begin
   exponent=0;
   for(i=1;i<17;i=i+1)if(bin_q8[i])exponent=i;
   normalized={bin_q8,8'b0}>>exponent;
   spectrum_normalize={exponent,normalized[7:0]};
  end
 endfunction
 function [15:0] spectrum_position;
  input [12:0] normalized;
  reg signed [18:0] position;
  begin
   position=$signed({1'b0,normalized})*19'sd13-19'sd22784;
   spectrum_position=position<0?16'd0:position>32512?16'd32512:position;
  end
 endfunction
 wire [15:0] range_min_hz=SPECTRUM_RANGE_CONTROL?spectrum_min_hz:16'd20;
 wire [15:0] range_max_hz=SPECTRUM_RANGE_CONTROL?spectrum_max_hz:16'd20000;
 reg [31:0] range_min_product,range_max_product;
 reg [15:0] range_min_stage,range_max_stage,range_min_stage2,range_max_stage2,range_min_ready,range_max_ready;
 reg [12:0] range_min_normalized,range_max_normalized;
 reg [15:0] range_start_q8,range_end_q8;
 reg [335:0] pending_status,active_status;
 localparam FHD=VIDEO_MODE==1||VIDEO_MODE==3;
 wire pixel_clk,serial_clk,locked,pr,sr;
 video_clocks_gowin #(.VIDEO_MODE(VIDEO_MODE)) clocks(sys_clk,rst_n,serial_clk,pixel_clk,locked);
 reset_sync source_reset(sys_clk,rst_n&&locked,sr);
 // Keep reset asserted while the generated clock starts; release in pixel
 // domain only after the reference-domain lock/reset synchronizer is ready.
 reset_sync pixel_reset(pixel_clk,sr,pr);
 // Pipeline the Hz multiply, log normalization and position arithmetic. Carry
 // the Hz labels through the same stages so each mailbox payload is coherent.
 always @(posedge sys_clk or negedge sr)
  if(!sr)begin
   range_min_product<=27480;range_max_product<=27480000;
   range_min_stage<=20;range_max_stage<=20000;range_min_ready<=20;range_max_ready<=20000;
   range_min_stage2<=20;range_max_stage2<=20000;
   range_min_normalized<=13'd1708;range_max_normalized<=13'd4259;
   range_start_q8<=0;range_end_q8<=32512;
  end else begin
   range_min_product<=range_min_hz*32'd1374;range_max_product<=range_max_hz*32'd1374;
   range_min_stage<=range_min_hz;range_max_stage<=range_max_hz;
   range_min_stage2<=range_min_stage;range_max_stage2<=range_max_stage;
   range_min_normalized<=spectrum_normalize(range_min_product[24:8]);
   range_max_normalized<=spectrum_normalize(range_max_product[24:8]);
   range_min_ready<=range_min_stage2;range_max_ready<=range_max_stage2;
   range_start_q8<=spectrum_position(range_min_normalized);
   range_end_q8<=spectrum_position(range_max_normalized);
  end
 wire [11:0] x;wire [10:0] y;wire de,hs,vs,frame_blank;
 video_timing #(.VIDEO_MODE(VIDEO_MODE)) timing(pixel_clk,pr,x,y,de,hs,vs,frame_blank);
 // Instrument pages use native output coordinates. The legacy 1080p bars
 // retain their original 960x540 logical coordinates at 2x scale.
 wire [10:0] vx=FHD&&TEST_PATTERN?x[11:1]:x[10:0];
 wire [10:0] vy=FHD&&TEST_PATTERN?{1'b0,y[10:1]}:y;
 wire [10:0] plot_x=vx-(FHD?11'd48:11'd32);
 wire plot_active=vx>=(FHD?48:32)&&vx<(FHD?1584:VIDEO_MODE==2?1248:544);
 wire [10:0] fhd_sample_column=plot_x/11'd3;
 wire [21:0] web_wave_scaled=plot_x*11'd862;
 wire [18:0] web_spectrum_scaled=plot_x*11'd215;
 wire [8:0] wave_addr=plot_active?(FHD?fhd_sample_column[8:0]:VIDEO_MODE==2?web_wave_scaled[19:11]:plot_x[8:0]):9'd0;
 wire [15:0] range_span_q8=active_status[335:320]-active_status[319:304];
 reg [24:0] range_product;
 reg [8:0] wave_addr_q;
 reg plot_active_q;
 reg [10:0] vx_q,vy_q;reg de_q,hs_q,vs_q;
 always @(posedge pixel_clk or negedge pr)
  if(!pr)begin
   range_product<=0;wave_addr_q<=0;plot_active_q<=0;
   vx_q<=0;vy_q<=0;de_q<=0;hs_q<=0;vs_q<=0;
  end else begin
   range_product<=wave_addr*range_span_q8;wave_addr_q<=wave_addr;plot_active_q<=plot_active;
   vx_q<=vx;vy_q<=vy;de_q<=de;hs_q<=hs;vs_q<=vs;
  end
 wire [8:0] display_wave_addr=SPECTRUM_RANGE_CONTROL?wave_addr_q:wave_addr;
 wire display_plot_active=SPECTRUM_RANGE_CONTROL?plot_active_q:plot_active;
 wire [16:0] range_position_q8={1'b0,active_status[319:304]}+
    (wave_addr_q==511?{1'b0,range_span_q8}:{1'b0,range_product[24:9]});
 wire [6:0] spectrum_addr=display_plot_active?(SPECTRUM_RANGE_CONTROL?range_position_q8[14:8]:
    FHD?fhd_sample_column[8:2]:VIDEO_MODE==2?web_spectrum_scaled[17:11]:plot_x[8:2]):7'd0;
 localparam ENVELOPE=VIDEO_MODE==2&&WAVE_SAMPLES_PER_POINT>1;
 wire signed [(ENVELOPE?32:16)-1:0] wave_storage;
 wire signed [31:0] wave_envelope=wave_storage;
 wire signed [15:0] wave_pcm=wave_envelope[15:0];
 wire signed [7:0] wave_sample,previous_wave_sample;wire [7:0] spectrum_height;wire snapshot_valid;
 wire [31:0] dropped_spectra;
  audio_display_cdc #(.WAVE_SAMPLES_PER_POINT(WAVE_SAMPLES_PER_POINT),.ROLLING_WAVE(WAVE_SAMPLES_PER_POINT>1),.WAVE_BITS(ENVELOPE?32:16),.MIN_MAX(ENVELOPE),.SMOOTH_SPECTRUM(SMOOTH_SPECTRUM),.HOLD_CONTROL(HOLD_CONTROL)) snapshots(sys_clk,sr,sample_valid,sample,bin_valid,bin_index,bin_power,
   pixel_clk,pr,frame_blank,display_wave_addr,spectrum_addr,wave_storage,spectrum_height,snapshot_valid,dropped_spectra,3'd0,wave_hold);
 // A short PCM trace resolves individual cycles; the original 503 ms
 // extrema history is retained separately as an unfilled overview.
 wire signed [15:0] trace_pcm;wire trace_valid;
 generate if(ENVELOPE)begin:detail
  wire [7:0] unused_spectrum;wire [31:0] unused_drops;
   audio_display_cdc #(.WAVE_SAMPLES_PER_POINT(2),.ROLLING_WAVE(1),.WAVE_BITS(16),.AVERAGE(1),.DYNAMIC_GROUP(1),.HOLD_CONTROL(HOLD_CONTROL)) trace(
   sys_clk,sr,sample_valid,sample,bin_valid,bin_index,bin_power,
    pixel_clk,pr,frame_blank,display_wave_addr,7'd0,trace_pcm,unused_spectrum,trace_valid,unused_drops,wave_period_select,wave_hold);
 end else begin:no_detail
  assign trace_pcm=wave_pcm;assign trace_valid=snapshot_valid;
 end endgenerate
 wire status_busy,status_valid;wire [335:0] status_data;
 cdc_mailbox #(.WIDTH(336)) status_transfer(sys_clk,sr,!status_busy,
  {range_end_q8,range_start_q8,range_max_ready,range_min_ready,audio_health,menu_state,status},
  status_busy,pixel_clk,pr,status_valid,status_data);
 reg signed [15:0] previous_wave_pcm;reg [8:0] previous_wave_addr;
 // Keep all 16 bits in the history. Magnify before 8-bit raster conversion
 // so quiet signals remain visible; saturate instead of wrapping at the rails.
 function signed [7:0] scale_wave;
  input signed [15:0] value;input [2:0] gain;
  reg signed [22:0] enlarged,scaled;
  begin
   enlarged=$signed({{7{value[15]}},value})<<<gain;scaled=enlarged>>>8;
   if(scaled>127)scale_wave=127;
   else if(scaled< -128)scale_wave=-128;
   else scale_wave=scaled[7:0];
  end
 endfunction
 assign wave_sample=scale_wave(trace_pcm,active_status[138:136]);
 assign previous_wave_sample=scale_wave(previous_wave_pcm,active_status[138:136]);
 wire signed [7:0] overview_max=snapshot_valid?scale_wave(wave_envelope[31:16],active_status[138:136]):8'sd0;
 wire signed [7:0] overview_min=snapshot_valid?scale_wave(wave_pcm,active_status[138:136]):8'sd0;
 reg [10:0] dx,dy;reg dde,dhs,dvs;
 always @(posedge pixel_clk or negedge pr)
  if(!pr)begin pending_status<=0;active_status<=0;previous_wave_pcm<=0;previous_wave_addr<=0;dx<=0;dy<=0;dde<=0;dhs<=0;dvs<=0;end
  else begin
   if(status_valid)pending_status<=status_data;
   if(frame_blank)active_status<=status_valid?status_data:pending_status;
   // Match synchronous dual-port RAM read latency.
   dx<=SPECTRUM_RANGE_CONTROL?vx_q:vx;dy<=SPECTRUM_RANGE_CONTROL?vy_q:vy;
   dde<=SPECTRUM_RANGE_CONTROL?de_q:de;dhs<=SPECTRUM_RANGE_CONTROL?hs_q:hs;dvs<=SPECTRUM_RANGE_CONTROL?vs_q:vs;
   // Retain the preceding sample across all repeated waveform columns.
   previous_wave_addr<=display_wave_addr;
   // Outside the plot, prime with sample zero after a bank exchange. This
   // avoids joining the first point to an uninitialized/previous-frame value.
   if(!display_plot_active||display_wave_addr!=previous_wave_addr)previous_wave_pcm<=trace_pcm;
  end
 wire [23:0] rgb,rgb_base;wire [9:0] blue,green,red;
 generate if(FHD&&TEST_PATTERN==0)begin:fhd
  acoustic_dashboard_fhd #(.DEMO_MODE(DEMO_MODE),.VIDEO_MODE(VIDEO_MODE)) panel(dx,dy,dde,snapshot_valid,wave_sample,previous_wave_sample,spectrum_height,active_status[127:0],rgb_base,pixel_clk,pr);
 end else if(VIDEO_MODE==2&&TEST_PATTERN==0)begin:chinese
  acoustic_dashboard_zh #(.DEMO_MODE(DEMO_MODE),.AUDIO_RATE_HZ(AUDIO_RATE_HZ),.BOARD_CONTROLS(BOARD_CONTROLS),.BOARD_AUTOTEST(BOARD_AUTOTEST),.BOARD_NETWORK(BOARD_NETWORK),.BOARD_POWER(BOARD_POWER),.WAVE_ENVELOPE(ENVELOPE),.LOCAL_IP(LOCAL_IP),.SPECTRUM_RANGE_CONTROL(SPECTRUM_RANGE_CONTROL)) panel(dx,dy[9:0],dde,snapshot_valid&&trace_valid,wave_sample,previous_wave_sample,spectrum_height,active_status[127:0],rgb_base,pixel_clk,pr,overview_max,overview_min,active_status[287:272],active_status[303:288]);
 end else begin:legacy
  acoustic_dashboard #(.TEST_PATTERN(TEST_PATTERN),.VIDEO_MODE(FHD?1:VIDEO_MODE),.DEMO_MODE(DEMO_MODE),.PIPELINED(TEST_PATTERN==0)) panel(dx,dy[9:0],dde,snapshot_valid,wave_sample,previous_wave_sample,spectrum_height,active_status[127:0],rgb_base,pixel_clk,pr);
 end endgenerate
 wire menu_cover;wire [23:0] menu_rgb;
 hdmi_menu_panel settings_panel(dx,dy[9:0],dde,active_status[127:0],active_status[143:128],pixel_clk,pr,menu_cover,menu_rgb);
 wire health_cover;wire [23:0] health_rgb;
 audio_health_overlay health_panel(dx,dy[9:0],dde,active_status[271:144],pixel_clk,pr,health_cover,health_rgb);
 assign rgb=menu_cover?menu_rgb:health_cover?health_rgb:rgb_base;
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
