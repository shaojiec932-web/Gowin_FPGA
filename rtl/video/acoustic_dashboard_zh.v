// Full 1280x720 canvas. Decode, character lookup, then font/drawing stages.
// The compact ROM holds only dashboard glyphs; no framebuffer or external DDR.
module acoustic_dashboard_zh #(parameter DEMO_MODE=0,AUDIO_RATE_HZ=48000,BOARD_CONTROLS=0,BOARD_AUTOTEST=0,BOARD_NETWORK=0,BOARD_POWER=0,WAVE_ENVELOPE=0,parameter [31:0] LOCAL_IP=32'hc0a80ae6,parameter SPECTRUM_RANGE_CONTROL=0)(
 input [10:0] x,input [9:0] y,input de,snapshot_valid,
 input signed [7:0] wave_sample,previous_wave_sample,input [7:0] spectrum_height,
 input [127:0] status,output [23:0] rgb,input pixel_clk,rst_n,
 input signed [7:0] overview_max,overview_min,
 input [15:0] spectrum_min_hz,spectrum_max_hz);
 wire [15:0] range_min_hz=SPECTRUM_RANGE_CONTROL?spectrum_min_hz:16'd20;
 wire [15:0] range_max_hz=SPECTRUM_RANGE_CONTROL?spectrum_max_hz:16'd20000;
 `include "rtl/video/ui_zh_labels.vh"
 reg [15:0] font[0:FONT_ROWS-1];reg [7:0] labels[0:LABEL_BYTES-1];
 initial begin
  $readmemh("data/font16_zh.hex",font);
  $readmemh("data/ui_zh_labels.hex",labels);
 end
 wire signed [10:0] sample_extended={{3{wave_sample[7]}},wave_sample};
 wire signed [10:0] previous_extended={{3{previous_wave_sample[7]}},previous_wave_sample};
 wire signed [10:0] sample_times_three=sample_extended+(sample_extended<<<1);
 wire signed [10:0] previous_times_three=previous_extended+(previous_extended<<<1);
 wire signed [7:0] sample_scaled=sample_times_three>>>2;
 wire signed [7:0] previous_scaled=previous_times_three>>>2;
 wire [8:0] wave_center=WAVE_ENVELOPE?9'd244:9'd288;
 wire [8:0] current_y=wave_center-{{1{sample_scaled[7]}},sample_scaled};
 wire [8:0] previous_y=wave_center-{{1{previous_scaled[7]}},previous_scaled};
 wire signed [7:0] overview_high=overview_max>>>2,overview_low=overview_min>>>2;
 wire [8:0] overview_high_y=9'd396-{{1{overview_high[7]}},overview_high};
 wire [8:0] overview_low_y=9'd396-{{1{overview_low[7]}},overview_low};
 wire [15:0] rms=status[15:0],peak=status[31:16];
 reg battery_valid_display,battery_low_display;reg [7:0] battery_fill_width;
 always @(posedge pixel_clk or negedge rst_n)begin
  if(!rst_n)begin battery_valid_display<=0;battery_low_display<=0;battery_fill_width<=0;end
  else begin
   battery_valid_display<=status[87];
   battery_low_display<=status[79:72]<20;
   if(status[79:72]>=100)battery_fill_width<=120;
   else if(status[79:72]>=90)battery_fill_width<=108;
   else if(status[79:72]>=80)battery_fill_width<=96;
   else if(status[79:72]>=70)battery_fill_width<=84;
   else if(status[79:72]>=60)battery_fill_width<=72;
   else if(status[79:72]>=50)battery_fill_width<=60;
   else if(status[79:72]>=40)battery_fill_width<=48;
   else if(status[79:72]>=30)battery_fill_width<=36;
   else if(status[79:72]>=20)battery_fill_width<=24;
   else if(status[79:72]>=10)battery_fill_width<=12;
   else battery_fill_width<=0;
  end
 end
 wire [23:0] rms_scaled=rms*8'd152,peak_scaled=peak*8'd152;
 wire [7:0] rms_width=rms[15]?8'd152:rms_scaled[22:15];
 wire [7:0] peak_width=peak[15]?8'd152:peak_scaled[22:15];
 reg [23:0] background,ink;reg [5:0] text_id,text_col;
 reg [3:0] text_row,text_bit;reg text_enabled;
 reg [7:0] character;reg [3:0] nibble;reg character_override;
 integer local_x;
 function [7:0] hex_glyph;input [3:0] value;
  begin hex_glyph=value<10?DIGIT_BASE+value:HEX_BASE+value-10;end
 endfunction
 function [7:0] ip_octet_digit;input [7:0] octet;input [1:0] position;
  begin
   case(position)
    0:ip_octet_digit=octet>=100?DIGIT_BASE+octet/100:8'd0;
    1:ip_octet_digit=octet>=10?DIGIT_BASE+(octet/10)%10:8'd0;
    default:ip_octet_digit=DIGIT_BASE+octet%10;
   endcase
  end
 endfunction

 // Convert one binary bit per clock. Viewport labels are ready in 16 pixel
 // clocks during vertical blank; no decimal divider lies in the raster path.
 function [35:0] bcd_next;
  input [35:0] value;reg [35:0] next_value;integer d;
  begin
   next_value=value;
   for(d=0;d<5;d=d+1)
    if(next_value[16+d*4+:4]>=5)next_value[16+d*4+:4]=next_value[16+d*4+:4]+4'd3;
   bcd_next=next_value<<1;
  end
 endfunction
 reg [35:0] minimum_bcd_work,maximum_bcd_work;
 reg [15:0] minimum_bcd_seen,maximum_bcd_seen;
 reg [19:0] minimum_digits,maximum_digits;
 reg [4:0] bcd_remaining;
 wire [35:0] minimum_bcd_next=bcd_next(minimum_bcd_work);
 wire [35:0] maximum_bcd_next=bcd_next(maximum_bcd_work);
 always @(posedge pixel_clk or negedge rst_n)
  if(!rst_n)begin
   minimum_bcd_work<=0;maximum_bcd_work<=0;minimum_bcd_seen<=0;maximum_bcd_seen<=0;
   minimum_digits<=20'h00020;maximum_digits<=20'h20000;bcd_remaining<=0;
  end else if(minimum_bcd_seen!=range_min_hz||maximum_bcd_seen!=range_max_hz)begin
   minimum_bcd_work<={20'd0,range_min_hz};maximum_bcd_work<={20'd0,range_max_hz};
   minimum_bcd_seen<=range_min_hz;maximum_bcd_seen<=range_max_hz;bcd_remaining<=16;
  end else if(bcd_remaining!=0)begin
   minimum_bcd_work<=minimum_bcd_next;maximum_bcd_work<=maximum_bcd_next;
   bcd_remaining<=bcd_remaining-1'b1;
   if(bcd_remaining==1)begin minimum_digits<=minimum_bcd_next[35:16];maximum_digits<=maximum_bcd_next[35:16];end
  end
 // One character formatter, evaluated from registered label coordinates.
 function [8:0] numeric_character;
  input [5:0] label_id,column;input [127:0] st;input [15:0] minimum_hz,maximum_hz;input [19:0] minimum_bcd,maximum_bcd;
  reg override_digit;reg [7:0] digit,percentage,octet,dot_glyph;reg [3:0] nybble;reg [15:0] period_bcd;
  integer address_offset,address_start,address_len,octet_index,digit_position;
  reg [15:0] frequency;
  reg [19:0] frequency_digits;
  begin
   override_digit=0;digit=0;nybble=0;octet=0;dot_glyph=0;
   address_offset=0;address_start=0;address_len=0;octet_index=0;digit_position=0;
   percentage=st[87]?(st[79:72]>100?8'd100:st[79:72]):8'd0;period_bcd=16'h0021;
   frequency=0;frequency_digits=0;
  if(label_id==TXT_SPEC_INFO&&((column<5)||(column>=11&&column<16)))begin
   frequency=column<5?minimum_hz:maximum_hz;
   frequency_digits=column<5?minimum_bcd:maximum_bcd;
   case(column<5?column:column-11)
    0:digit=frequency<10000?8'd0:DIGIT_BASE+frequency_digits[19:16];
    1:digit=frequency<1000?8'd0:DIGIT_BASE+frequency_digits[15:12];
    2:digit=frequency<100?8'd0:DIGIT_BASE+frequency_digits[11:8];
    3:digit=frequency<10?8'd0:DIGIT_BASE+frequency_digits[7:4];
    default:digit=DIGIT_BASE+frequency_digits[3:0];
   endcase
   override_digit=1;
  end
  if(label_id==TXT_RMS_VALUE&&column>=4&&column<8)begin
   nybble=st[15:0]>>((7-column)*4);digit=hex_glyph(nybble);override_digit=1;
  end
  if(label_id==TXT_PEAK_VALUE&&column>=4&&column<8)begin
   nybble=st[31:16]>>((7-column)*4);digit=hex_glyph(nybble);override_digit=1;
  end
  if(label_id==TXT_NET_DIAG&&column>=3&&column<18)begin
   override_digit=1;digit=8'd0;address_offset=column-3;dot_glyph=labels[TXT_NET_DIAG*64+6];
   for(octet_index=0;octet_index<4;octet_index=octet_index+1)begin
    case(octet_index)
     0:octet=LOCAL_IP[31:24];1:octet=LOCAL_IP[23:16];
     2:octet=LOCAL_IP[15:8];default:octet=LOCAL_IP[7:0];
    endcase
    address_len=octet>=100?3:octet>=10?2:1;
    if(address_offset>=address_start&&address_offset<address_start+address_len)begin
     digit_position=3-address_len+address_offset-address_start;
     digit=ip_octet_digit(octet,digit_position[1:0]);
    end else if(octet_index<3&&address_offset==address_start+address_len)digit=dot_glyph;
    address_start=address_start+address_len+(octet_index<3?1:0);
   end
  end
  if(label_id==TXT_ATT_VALUE&&column==3)begin digit=DIGIT_BASE+st[94:92];override_digit=1;end
  if(label_id==TXT_BOARD_DIAG||label_id==TXT_POWER_DIAG)begin
   override_digit=1;
   case(column)
    4:digit=DIGIT_BASE+st[95];
    10:digit=DIGIT_BASE+st[82];
    16:digit=DIGIT_BASE+st[84];
    20:digit=DIGIT_BASE+st[86];
    24:digit=DIGIT_BASE+st[85];
    28:digit=hex_glyph((BOARD_NETWORK||BOARD_POWER)?{1'b0,st[110:108]}:st[111:108]);
    33,34,35,36:begin nybble=st[127:112]>>((36-column)*4);digit=hex_glyph(nybble);end
    41,42,43,44:begin nybble=st[79:64]>>((44-column)*4);digit=hex_glyph(nybble);end
    48,49,50:begin nybble=(BOARD_NETWORK?{1'b0,st[106:96]}:st[107:96])>>((50-column)*4);digit=hex_glyph(nybble);end
    54:begin digit=DIGIT_BASE+st[111];override_digit=BOARD_NETWORK||BOARD_POWER;end
    default:override_digit=0;
   endcase
  end
  if(label_id==TXT_WAVE_BOARD&&column>=3&&column<=6)begin
   case(st[114:112])
    0:period_bcd=16'h0021;1:period_bcd=16'h0042;2:period_bcd=16'h0084;
    3:period_bcd=16'h0168;4:period_bcd=16'h0336;5:period_bcd=16'h0671;
    6:period_bcd=16'h1342;default:period_bcd=16'h2684;
   endcase
   nybble=period_bcd>>((6-column)*4);digit=hex_glyph(nybble);override_digit=1;
  end
  if(label_id==TXT_COUNT&&column>=2&&column<10)begin
   nybble=st[63:32]>>((9-column)*4);digit=hex_glyph(nybble);override_digit=1;
  end
  if(label_id==TXT_SOC&&st[87])case(column)
   0:begin digit=DIGIT_BASE+percentage/100;override_digit=1;end
   1:begin digit=DIGIT_BASE+(percentage/10)%10;override_digit=1;end
   2:begin digit=DIGIT_BASE+percentage%10;override_digit=1;end
  endcase
   numeric_character={override_digit,digit};
  end
 endfunction
 // Instrument layout: status strip, full-width time trace and log spectrum.
 wire [10:0] spectrum_pixels_product={3'd0,spectrum_height}+({3'd0,spectrum_height}<<2);
 wire [7:0] spectrum_pixels=spectrum_pixels_product[10:3];
 always @*begin
  background=24'h101513;ink=24'hd3ddd7;
  text_id=TXT_TITLE;text_col=0;text_row=y[3:0];text_bit=x[3:0];
  text_enabled=0;local_x=0;nibble=0;character=0;character_override=0;
  if(y<96)background=24'h202824;
  if(y==95)background=24'h46534c;
  if(x>=32&&x<1248&&y>=144&&y<432)begin
   background=24'h0b1110;
   if(WAVE_ENVELOPE)begin
    if(y>=344&&y<360)background=24'h141c19;
    if(x[6:0]==32&&(y<=344||y>=360))background=24'h34423b;
    if(y==144||y==344||y==360||y==432)background=24'h34423b;
    if((y==196||y==244||y==292)&&x[2:0]==0)background=24'h202c27;
    if(y==244||y==396)background=24'h52635a;
   end else begin
    if(x[6:0]==32||y==144||y==192||y==240||y==288||y==336||y==384||y==431)
     background=24'h34423b;
    if(y==288)background=24'h52635a;
   end
  end
  if(x>=32&&x<1248&&y>=480&&y<632)begin
   background=24'h0b1110;
   if(x[6:0]==32||y==480||y==518||y==556||y==594||y==631)background=24'h34423b;
   if(snapshot_valid&&x[2:0]<6&&y>=632-spectrum_pixels)
    background=x<448?24'heab35e:24'h63c8b5;
  end
  if(x>=32&&x<320&&y>=24&&y<56)begin
   text_enabled=1;text_id=TXT_TITLE;text_col=(x-32)>>5;text_row=(y-24)>>1;text_bit=(x-32)>>1;ink=24'hffffff;
  end else if(BOARD_CONTROLS&&x>=656&&x<944&&y>=32&&y<48)begin
   text_enabled=1;text_id=TXT_NET_DIAG;text_col=(x-656)>>4;ink=24'hd3ddd7;
  end else if(BOARD_CONTROLS&&x>=32&&x<224&&y>=64&&y<80)begin
   text_enabled=1;text_id=status[80]?TXT_INPUT_MIC:TXT_INPUT_LINE;text_col=(x-32)>>4;ink=status[80]?24'heab35e:24'h63d8bd;
  end else if(BOARD_CONTROLS&&x>=256&&x<496&&y>=64&&y<80)begin
   text_enabled=1;text_id=status[88]?TXT_FILTER_BYPASS:status[91:90]==0?TXT_FILTER_LOW:status[91:90]==1?TXT_FILTER_HIGH:TXT_FILTER_BAND;text_col=(x-256)>>4;ink=24'h63c8b5;
  end else if(BOARD_CONTROLS&&x>=520&&x<640&&y>=64&&y<80)begin
   text_enabled=1;text_id=status[83]?TXT_CONNECTED:TXT_DISCONNECTED;text_col=(x-520)>>4;ink=status[83]?24'h80c69a:24'hdc8668;
  end else if(BOARD_CONTROLS&&x>=704&&x<832&&y>=64&&y<80)begin
   text_enabled=1;text_id=status[81]?TXT_ALARM:TXT_NORMAL;text_col=(x-704)>>4;ink=status[81]?24'hdc8668:24'h80c69a;
  end else if(BOARD_CONTROLS&&x>=1080&&x<1144&&y>=36&&y<52&&battery_valid_display)begin
   text_enabled=1;text_id=TXT_SOC;text_col=(x-1080)>>4;text_row=y-36;text_bit=x-1080;ink=24'h102018;
  end else if(x>=32&&x<1248&&y>=112&&y<128)begin
   if(x<352)begin text_enabled=1;text_id=TXT_WAVE;text_col=(x-32)>>4;end
   else if(x>=672&&x<960)begin text_enabled=1;text_id=(AUDIO_RATE_HZ==48828&&status[115])?TXT_BOARD_NOTE:AUDIO_RATE_HZ==48828?TXT_WAVE_BOARD:TXT_WAVE_INFO;text_col=(x-672)>>4;ink=status[115]?24'heab35e:24'hd3ddd7;end
  end else if(x>=32&&x<1248&&y>=456&&y<472)begin
   text_row=y-456;
   if(x<352)begin text_enabled=1;text_id=TXT_SPECTRUM;text_col=(x-32)>>4;end
   else if(x>=592&&x<1120)begin text_enabled=1;text_id=TXT_SPEC_INFO;text_col=(x-592)>>4;end
  end
  if(BOARD_CONTROLS&&x>=500&&x<508&&y>=68&&y<76)background=status[83]?24'h80c69a:24'hdc8668;
  if(BOARD_CONTROLS&&x>=1056&&x<1184&&y>=28&&y<60)begin
   background=(x==1056||x==1183||y==28||y==59)?24'h87958d:24'h101513;
   if(battery_valid_display&&x>=1060&&x<1060+battery_fill_width&&y>=32&&y<56)
    background=battery_low_display?24'hdc8668:status[86]?24'heab35e:24'h80c69a;
  end
  if(BOARD_CONTROLS&&x>=1184&&x<1192&&y>=38&&y<50)background=24'h87958d;
  if(BOARD_CONTROLS&&status[127]&&x>=1200&&x<1224&&y>=112&&y<128&&
     ((x>=1204&&x<1210)||(x>=1214&&x<1220))&&y>=115&&y<125)background=24'hdc8668;
  if(!BOARD_CONTROLS&&!snapshot_valid&&x>=32&&x<1248&&y>=480&&y<496)begin
   text_enabled=1;text_id=TXT_WAITING;text_col=(x-32)>>4;
  end
  {character_override,character}=numeric_character(text_id,text_col,status,range_min_hz,range_max_hz,minimum_digits,maximum_digits);
 end
 reg [11:0] lookup_address;reg [127:0] lookup_status;
 wire [8:0] registered_digit=numeric_character(lookup_address[11:6],lookup_address[5:0],lookup_status,range_min_hz,range_max_hz,minimum_digits,maximum_digits);
 reg [3:0] lookup_row,lookup_bit;reg [23:0] lookup_background,lookup_ink;
 reg lookup_de,lookup_text,lookup_wave;reg [8:0] lookup_y,lookup_current,lookup_previous;
 reg lookup_overview;reg [8:0] lookup_overview_high,lookup_overview_low;
 wire wave_segment=(lookup_y>=lookup_current&&lookup_y<=lookup_previous)||
                   (lookup_y>=lookup_previous&&lookup_y<=lookup_current);
 wire overview_outline=lookup_y==lookup_overview_high||lookup_y==lookup_overview_low;
 reg [FONT_CHAR_BITS-1:0] selected_character;reg [3:0] selected_row,selected_bit;
 reg [23:0] selected_background,selected_ink;reg selected_de,selected_text;
 reg [15:0] glyph_row;reg [23:0] stage_background,stage_ink;
 reg [3:0] stage_bit;reg stage_de,stage_text;
 always @(posedge pixel_clk)glyph_row<=font[{selected_character,selected_row}];
 always @(posedge pixel_clk or negedge rst_n)
  if(!rst_n)begin
   lookup_address<=0;lookup_status<=0;lookup_row<=0;lookup_bit<=0;
   lookup_background<=0;lookup_ink<=0;lookup_de<=0;lookup_text<=0;lookup_wave<=0;
   lookup_y<=0;lookup_current<=0;lookup_previous<=0;
   lookup_overview<=0;lookup_overview_high<=0;lookup_overview_low<=0;
   selected_character<=0;selected_row<=0;selected_bit<=0;selected_background<=0;
   selected_ink<=0;selected_de<=0;selected_text<=0;
   stage_background<=0;stage_ink<=0;stage_bit<=0;stage_de<=0;stage_text<=0;
  end
  else begin
   lookup_address<={text_id,text_col};lookup_status<=status;
   lookup_row<=text_row;lookup_bit<=text_bit;lookup_background<=background;lookup_ink<=ink;
   lookup_de<=de;lookup_text<=text_enabled;
   lookup_wave<=snapshot_valid&&x>=32&&x<1248&&y>=144&&y<=(WAVE_ENVELOPE?344:432);
   lookup_y<=y[8:0];lookup_current<=current_y;lookup_previous<=previous_y;
   lookup_overview<=WAVE_ENVELOPE&&snapshot_valid&&x>=32&&x<1248&&y>=360&&y<=432;
   lookup_overview_high<=overview_high_y;lookup_overview_low<=overview_low_y;
   selected_character<=registered_digit[8]?registered_digit[7:0]:labels[lookup_address];selected_row<=lookup_row;
   selected_bit<=lookup_bit;selected_background<=lookup_wave&&wave_segment?24'h63d8bd:
       lookup_overview&&overview_outline?24'heab35e:lookup_background;
   selected_ink<=lookup_ink;selected_de<=lookup_de;selected_text<=lookup_text;
   stage_background<=selected_background;stage_ink<=selected_ink;stage_bit<=selected_bit;
   stage_de<=selected_de;stage_text<=selected_text;
  end
 assign rgb=!stage_de?24'd0:(stage_text&&glyph_row[15-stage_bit]?stage_ink:stage_background);
endmodule
