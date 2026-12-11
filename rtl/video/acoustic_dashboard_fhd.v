// Native 1920x1080 dashboard: 32px glyphs, 64px title, no framebuffer.
// Decode, label lookup and synchronous font read each take one pixel clock.
module acoustic_dashboard_fhd #(parameter DEMO_MODE=0,VIDEO_MODE=1)(
 input [10:0] x,y,input de,snapshot_valid,
 input signed [7:0] wave_sample,previous_wave_sample,input [7:0] spectrum_height,
 input [127:0] status,output [23:0] rgb,input pixel_clk,rst_n);
 `include "rtl/video/ui_zh_labels.vh"
 reg [31:0] font[0:FONT32_ROWS-1];reg [7:0] labels[0:LABEL_BYTES-1];
 initial begin
  $readmemh("data/font32_zh.hex",font);
  $readmemh("data/ui_zh_labels.hex",labels);
 end
 // 9/8 vertical scale: signed 8-bit samples fit the 288px waveform height.
 wire signed [11:0] sample_extended={{4{wave_sample[7]}},wave_sample};
 wire signed [11:0] previous_extended={{4{previous_wave_sample[7]}},previous_wave_sample};
 wire signed [11:0] sample_times_nine=sample_extended+(sample_extended<<<3);
 wire signed [11:0] previous_times_nine=previous_extended+(previous_extended<<<3);
 wire signed [8:0] sample_scaled=sample_times_nine>>>3;
 wire signed [8:0] previous_scaled=previous_times_nine>>>3;
 wire [9:0] current_y=10'd360-{sample_scaled[8],sample_scaled};
 wire [9:0] previous_y=10'd360-{previous_scaled[8],previous_scaled};
 wire [15:0] rms=status[15:0],peak=status[31:16];
 wire [7:0] percent=status[79:72]>100?8'd100:status[79:72];
 wire [8:0] rms_width=rms[15]?9'd256:{1'b0,rms[14:7]};
 wire [8:0] peak_width=peak[15]?9'd256:{1'b0,peak[14:7]};
 wire [9:0] spectrum_scaled={2'd0,spectrum_height}+{3'd0,spectrum_height[7:1]};
 wire [10:0] spectrum_top=11'd936-spectrum_scaled;
 wire [10:0] plot_x=x-11'd48;
 wire [3:0] spectrum_subcolumn=plot_x%11'd12;
 reg [23:0] background,ink;reg [5:0] text_id,text_col;
 reg [4:0] text_row,text_bit;reg text_enabled;
 reg [7:0] character;reg [3:0] nibble;reg character_override;
 function [7:0] hex_glyph;input [3:0] value;
  begin hex_glyph=value<10?DIGIT_BASE+value:HEX_BASE+value-10;end
 endfunction
 // All text cell sizes are powers of two; no glyph resampling at the panel.
 always @*begin
  background=24'h0b1320;ink=24'hc6d4e5;
  text_id=TXT_TITLE;text_col=0;text_row=0;text_bit=0;
  text_enabled=0;nibble=0;character=0;character_override=0;
  if(y<144||y>=992)background=24'h152638;
  if(y==143||y==992)background=24'h26384c;
  if(x>=1608&&x<1896&&y>=160&&y<984)background=24'h122234;
  if(x>=48&&x<1584&&y>=216&&y<=504)begin
   background=24'h07101b;
   if(x==48||x==240||x==432||x==624||x==816||x==1008||x==1200||x==1392||
      y==216||y==288||y==360||y==432||y==504)background=24'h26384c;
  end
  if(x>=48&&x<1584&&y>=624&&y<936)begin
   background=24'h07101b;
   if(x==48||x==240||x==432||x==624||x==816||x==1008||x==1200||x==1392||
      y==624||y==702||y==780||y==858||y==935)background=24'h26384c;
   if(snapshot_valid&&spectrum_subcolumn<9&&y>=spectrum_top)
    background=y<702?24'hf5bc59:24'h4ba3e3;
  end
  if(x>=1632&&x<1888&&y>=256&&y<268)background=x-1632<rms_width?24'h48dfc6:24'h293a4f;
  if(x>=1632&&x<1888&&y>=376&&y<388)background=x-1632<peak_width?24'hf5bc59:24'h293a4f;
  if(x>=1632&&x<1888&&y>=508&&y<548)background=status[81]?24'hb94042:24'h245447;
  if(x>=48&&x<560&&y>=32&&y<96)begin
   text_enabled=1;text_id=TXT_TITLE;text_col=(x-48)>>6;text_row=(y-32)>>1;text_bit=(x-48)>>1;ink=24'hffffff;
  end else if(x>=48&&x<1200&&y>=104&&y<136)begin
   text_enabled=1;text_id=DEMO_MODE?TXT_SUB_DEMO:TXT_SUB_LIVE;
   text_col=(x-48)>>5;text_row=y-104;text_bit=x-48;
  end else if(x>=1504&&x<1888&&y>=56&&y<88)begin
   text_enabled=1;text_id=VIDEO_MODE==3?TXT_VIDEO_FHD24:TXT_VIDEO_FHD;text_col=(x-1504)>>5;
   text_row=y-56;text_bit=x-1504;ink=24'h48dfc6;
  end else if(x>=48&&x<1584&&y>=168&&y<200)begin
   if(x<432)begin text_enabled=1;text_id=TXT_WAVE;text_col=(x-48)>>5;text_bit=x-48;end
   else if(x>=1040)begin text_enabled=1;text_id=TXT_WAVE_INFO;text_col=(x-1040)>>5;text_bit=x-1040;end
   text_row=y-168;
  end else if(x>=48&&x<1584&&y>=576&&y<608)begin
   if(x<432)begin text_enabled=1;text_id=TXT_SPECTRUM;text_col=(x-48)>>5;text_bit=x-48;end
   else if(x>=848)begin text_enabled=1;text_id=TXT_SPEC_INFO;text_col=(x-848)>>5;text_bit=x-848;end
   text_row=y-576;
  end else if(x>=48&&x<1584&&y>=944&&y<976)begin
   text_row=y-944;
   if(x<304)begin text_enabled=1;text_id=TXT_FREQ_ZERO;text_col=(x-48)>>5;text_bit=x-48;end
   else if(x>=768&&x<992)begin text_enabled=1;text_id=TXT_FREQ_MID;text_col=(x-768)>>5;text_bit=x-768;end
   else if(x>=1392)begin text_enabled=1;text_id=TXT_FREQ_MAX;text_col=(x-1392)>>5;text_bit=x-1392;end
  end else if(x>=48&&x<1584&&y>=1000&&y<1032)begin
   text_enabled=1;text_id=DEMO_MODE?TXT_FOOT_DEMO:TXT_FOOT_LIVE;
   text_col=(x-48)>>5;text_row=y-1000;text_bit=x-48;
  end else if(x>=48&&x<1584&&y>=1040&&y<1072)begin
   text_enabled=1;text_id=DEMO_MODE?TXT_FOOT_OFF:TXT_FOOT_READY;
   text_col=(x-48)>>5;text_row=y-1040;text_bit=x-48;
  end else if(x>=1632&&x<1888&&y>=168&&y<976)begin
   text_col=(x-1632)>>5;text_bit=x-1632;text_enabled=1;
   if(y<200)begin text_id=TXT_STATUS;text_row=y-168;ink=24'hffffff;end
   else if(y>=216&&y<248)begin text_id=TXT_RMS;text_row=y-216;end
   else if(y>=280&&y<312)begin text_id=TXT_RMS_VALUE;text_row=y-280;end
   else if(y>=336&&y<368)begin text_id=TXT_PEAK;text_row=y-336;end
   else if(y>=400&&y<432)begin text_id=TXT_PEAK_VALUE;text_row=y-400;end
   else if(y>=464&&y<496)begin text_id=TXT_EVENT;text_row=y-464;end
   else if(y>=512&&y<544)begin text_id=status[81]?TXT_ALARM:TXT_NORMAL;text_row=y-512;ink=24'hffffff;end
   else if(y>=568&&y<600)begin text_id=TXT_COUNT_LABEL;text_row=y-568;end
   else if(y>=608&&y<640)begin text_id=TXT_COUNT_VALUE;text_row=y-608;end
   else if(y>=672&&y<704)begin text_id=TXT_NETWORK;text_row=y-672;end
   else if(y>=720&&y<752)begin text_id=DEMO_MODE?TXT_DISABLED:(status[83]?TXT_CONNECTED:TXT_DISCONNECTED);text_row=y-720;end
   else if(y>=784&&y<816)begin text_id=TXT_OUTPUT;text_row=y-784;end
   else if(y>=832&&y<864)begin text_id=DEMO_MODE?TXT_DISABLED:(status[89]?TXT_MUTED:TXT_ENABLED);text_row=y-832;end
   else if(y>=896&&y<928)begin text_id=TXT_BATTERY;text_row=y-896;end
   else if(y>=944&&y<976)begin text_id=(!DEMO_MODE&&status[87])?TXT_SOC:TXT_UNMONITORED;text_row=y-944;end
   else text_enabled=0;
  end
  if(!snapshot_valid&&x>=48&&x<1584&&y>=520&&y<552)begin
   text_enabled=1;text_id=TXT_WAITING;text_col=(x-48)>>5;text_row=y-520;text_bit=x-48;
  end
  if(text_id==TXT_RMS_VALUE&&text_col>=4&&text_col<8)begin
   nibble=rms>>((7-text_col)*4);character=hex_glyph(nibble);character_override=1;
  end
  if(text_id==TXT_PEAK_VALUE&&text_col>=4&&text_col<8)begin
   nibble=peak>>((7-text_col)*4);character=hex_glyph(nibble);character_override=1;
  end
  if(text_id==TXT_COUNT_VALUE&&text_col<8)begin
   nibble=status[63:32]>>((7-text_col)*4);character=hex_glyph(nibble);character_override=1;
  end
  if(text_id==TXT_SOC)case(text_col)
   3:begin character=DIGIT_BASE+percent/100;character_override=1;end
   4:begin character=DIGIT_BASE+(percent/10)%10;character_override=1;end
   5:begin character=DIGIT_BASE+percent%10;character_override=1;end
  endcase
 end
 reg [11:0] lookup_address;reg [7:0] lookup_character;reg lookup_override;
 reg [4:0] lookup_row,lookup_bit;reg [23:0] lookup_background,lookup_ink;
 reg lookup_de,lookup_text,lookup_wave;reg [9:0] lookup_y,lookup_current,lookup_previous;
 wire wave_segment=(lookup_y>=lookup_current&&lookup_y<=lookup_previous)||
                   (lookup_y>=lookup_previous&&lookup_y<=lookup_current);
 reg [FONT_CHAR_BITS-1:0] selected_character;reg [4:0] selected_row,selected_bit;
 reg [23:0] selected_background,selected_ink;reg selected_de,selected_text;
 reg [31:0] glyph_row;reg [23:0] stage_background,stage_ink;
 reg [4:0] stage_bit;reg stage_de,stage_text;
 always @(posedge pixel_clk)glyph_row<=font[{selected_character,selected_row}];
 always @(posedge pixel_clk or negedge rst_n)
  if(!rst_n)begin
   lookup_address<=0;lookup_character<=0;lookup_override<=0;lookup_row<=0;lookup_bit<=0;
   lookup_background<=0;lookup_ink<=0;lookup_de<=0;lookup_text<=0;lookup_wave<=0;
   lookup_y<=0;lookup_current<=0;lookup_previous<=0;
   selected_character<=0;selected_row<=0;selected_bit<=0;selected_background<=0;
   selected_ink<=0;selected_de<=0;selected_text<=0;
   stage_background<=0;stage_ink<=0;stage_bit<=0;stage_de<=0;stage_text<=0;
  end else begin
   lookup_address<={text_id,text_col};lookup_character<=character;lookup_override<=character_override;
   lookup_row<=text_row;lookup_bit<=text_bit;lookup_background<=background;lookup_ink<=ink;
   lookup_de<=de;lookup_text<=text_enabled;
   lookup_wave<=snapshot_valid&&x>=48&&x<1584&&y>=216&&y<=504;
   lookup_y<=y[9:0];lookup_current<=current_y;lookup_previous<=previous_y;
   selected_character<=lookup_override?lookup_character:labels[lookup_address];selected_row<=lookup_row;
   selected_bit<=lookup_bit;selected_background<=lookup_wave&&wave_segment?24'h48dfc6:lookup_background;
   selected_ink<=lookup_ink;selected_de<=lookup_de;selected_text<=lookup_text;
   stage_background<=selected_background;stage_ink<=selected_ink;stage_bit<=selected_bit;
   stage_de<=selected_de;stage_text<=selected_text;
  end
 assign rgb=!stage_de?24'd0:(stage_text&&glyph_row[31-stage_bit]?stage_ink:stage_background);
endmodule
