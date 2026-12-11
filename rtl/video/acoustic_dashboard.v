// Logical canvas: 1080p 960x540 (2x scale upstream); SVGA 800x600.
// 720p uses the SVGA dashboard layout at 1x inside its 1280x720 canvas.
// Text is an 8x16 logical cell, not a framebuffer.
// Hex values are explicitly labelled; spectrum height is relative log power.
module acoustic_dashboard #(parameter TEST_PATTERN=0,VIDEO_MODE=1,DEMO_MODE=0,PIPELINED=0)(
 input [10:0] x,input [9:0] y,input de,snapshot_valid,
 input signed [7:0] wave_sample,previous_wave_sample,input [7:0] spectrum_height,
 input [127:0] status,output reg [23:0] rgb,input pixel_clk,rst_n);
 localparam SPEC_BOTTOM=VIDEO_MODE==1?472:488,
  PANEL_RIGHT=VIDEO_MODE==1?936:784, PANEL_BOTTOM=VIDEO_MODE==1?536:544,
  METER_WIDTH=VIDEO_MODE==1?344:192;
 reg [7:0] font[0:1023];initial $readmemh("data/font8x8.hex",font);
 wire [15:0] rms=status[15:0],peak=status[31:16],soc=status[79:64];
 wire event_active=status[81],link_up=status[83],battery_valid=status[87];
 wire signed [10:0] wave_y=11'sd176-($signed(wave_sample)>>>1);
 wire signed [10:0] previous_y=11'sd176-($signed(previous_wave_sample)>>>1);
 wire signed [10:0] wave_min=wave_y<previous_y?wave_y:previous_y;
 wire signed [10:0] wave_max=wave_y>previous_y?wave_y:previous_y;
 wire [8:0] rms_width=rms[15]?METER_WIDTH:((rms*METER_WIDTH)>>15);
 wire [8:0] peak_width=peak[15]?METER_WIDTH:((peak*METER_WIDTH)>>15);
 integer col,row,idx;reg [7:0] ch,font_row;reg [23:0] ink,background_rgb;
 reg [7:0] battery_percent;
 function [7:0] text_at;input [319:0] text;input integer pos,len;
  begin if(pos>=0&&pos<len)text_at=text>>((len-1-pos)*8);else text_at=8'd32;end
 endfunction
 function [7:0] hex_digit;input [3:0] n;
  begin hex_digit=n<10?8'd48+n:8'd65+n-10;end
 endfunction
 always @* begin
  background_rgb=24'h0b1320;ch=32;ink=24'hc6d4e5;
  col=x>>3;row=y>>4;idx=col-4;
  battery_percent=soc[15:8]>100?100:soc[15:8];
  if(y<64)background_rgb=24'h152638;
  if(x>=568&&x<PANEL_RIGHT&&y>=80&&y<PANEL_BOTTOM)background_rgb=24'h122234;
  if(x>=32&&x<544&&y>=112&&y<=240)begin
   background_rgb=24'h07101b;
   if(x[5:0]==32||y==112||y==176||y==240)background_rgb=24'h26384c;
   if(snapshot_valid&&$signed({1'b0,y})>=wave_min&&$signed({1'b0,y})<=wave_max)background_rgb=24'h48dfc6;
  end
  if(x>=32&&x<544&&y>=296&&y<SPEC_BOTTOM)begin
   background_rgb=24'h07101b;
   if(x[5:0]==32||y==344||y==392||y==440||y==SPEC_BOTTOM-1)background_rgb=24'h26384c;
   if(snapshot_valid&&x[1:0]!=3&&y>=SPEC_BOTTOM-spectrum_height)
    background_rgb=y<344?24'hf5bc59:24'h4ba3e3;
  end
  if(x>=576&&x<576+METER_WIDTH&&y>=100&&y<110)background_rgb=(x-576<rms_width)?24'h48dfc6:24'h293a4f;
  if(x>=576&&x<576+METER_WIDTH&&y>=164&&y<174)background_rgb=(x-576<peak_width)?24'hf5bc59:24'h293a4f;
  if(x>=576&&x<PANEL_RIGHT-16&&y>=224&&y<240)background_rgb=event_active?24'hb94042:24'h245447;
  case(row)
   1:begin ch=text_at("EDGE ACOUSTIC TERMINAL",idx,22);ink=24'hffffff;end
   2:ch=DEMO_MODE?text_at("HDMI UI DEMO / INTERNAL TEST DATA",idx,33):text_at("FPGA LOCAL ANALYSIS   48 KHZ",idx,28);
   5:ch=text_at("FILTERED WAVEFORM / 512 SAMPLES",idx,31);
   16:ch=text_at("10.67 MS SNAPSHOT",idx,17);
   17:ch=text_at("FFT 1024 / 128 BANDS / REL POWER",idx,32);
   30,31:if(row==(VIDEO_MODE==1?30:31))begin
    if(col<23)ch=text_at("0 HZ",idx,4);
    else if(col<43)ch=text_at("12 KHZ",col-33,6);
    else ch=text_at("24 KHZ",col-62,6);
   end
   32,33:if(row==(VIDEO_MODE==1?32:33))
    ch=DEMO_MODE?text_at("DISPLAY: INTERNAL DEMO DATA",idx,27):
     (snapshot_valid?text_at("DISPLAY: LIVE SNAPSHOTS",idx,23):text_at("DISPLAY: WAITING FOR AUDIO / FFT",idx,32));
   35:if(VIDEO_MODE!=1)ch=DEMO_MODE?text_at("INTERNAL 1500 HZ SINE / TEST SPECTRUM",idx,37):text_at("WAVE / SPECTRUM FROM PROCESSED PCM",idx,34);
   36:if(VIDEO_MODE!=1)ch=DEMO_MODE?text_at("HDMI DISPLAY ONLY / PERIPHERALS OFF",idx,35):text_at("DVI VIDEO ONLY - AUDIO VIA PCM5102A",idx,35);
  endcase
  if(col>=72)begin
   idx=col-72;
   case(row)
    5:ch=text_at("RMS",idx,3);
    7:if(idx<4)ch=text_at("HEX ",idx,4);else if(idx<8)ch=hex_digit(rms>>((7-idx)*4));else ch=32;
    9:ch=text_at("PEAK",idx,4);
    11:if(idx<4)ch=text_at("HEX ",idx,4);else if(idx<8)ch=hex_digit(peak>>((7-idx)*4));else ch=32;
    13:ch=text_at("ACOUSTIC EVENT",idx,14);
    14:ch=event_active?text_at("ALARM",idx,5):text_at("NORMAL",idx,6);
    15:if(idx<6)ch=text_at("COUNT ",idx,6);else if(idx<14)ch=hex_digit(status[63:32]>>((13-idx)*4));else ch=32;
    18:ch=text_at("NETWORK",idx,7);
    19:ch=DEMO_MODE?text_at("DISABLED",idx,8):(link_up?text_at("LINK UP",idx,7):text_at("LINK DOWN",idx,9));
    20:ch=status[82]?text_at("UPLOAD ON",idx,9):text_at("UPLOAD OFF",idx,10);
    23:ch=text_at("AUDIO CONFIG",idx,12);
    24:ch=DEMO_MODE?text_at("SOURCE: DEMO",idx,12):(status[80]?text_at("SOURCE: MIC",idx,11):text_at("SOURCE: LINE",idx,12));
    25:if(status[88])ch=text_at("FILTER: BYPASS",idx,14);
       else case(status[91:90])
        0:ch=text_at("FILTER: LOW PASS",idx,16);
        1:ch=text_at("FILTER: HIGH PASS",idx,17);
        default:ch=text_at("FILTER: BAND PASS",idx,17);
       endcase
    26:ch=DEMO_MODE?text_at("OUTPUT: DISABLED",idx,16):(status[89]?text_at("OUTPUT: MUTED",idx,13):text_at("OUTPUT: ACTIVE",idx,14));
    27:begin ch=text_at("GAIN STEP: ",idx,11);if(idx==11)ch=8'd48+status[94:92];end
    29:ch=text_at("BATTERY",idx,7);
    30:begin
     if(!battery_valid)ch=text_at("NOT AVAILABLE",idx,13);
     else if(idx==0)ch=8'd48+battery_percent/100;
     else if(idx==1)ch=8'd48+(battery_percent/10)%10;
     else if(idx==2)ch=8'd48+battery_percent%10;
     else if(idx==3)ch="%";else ch=32;
    end
    31:ch=DEMO_MODE?text_at("NOT MONITORED",idx,13):(status[85]?text_at("POWER: DC",idx,9):text_at("POWER: BATTERY",idx,14));
    32:ch=DEMO_MODE?8'd32:(status[86]?text_at("CHARGING",idx,8):text_at("NOT CHARGING",idx,12));
    default:ch=32;
   endcase
  end
 end
 wire [7:0] glyph;wire [2:0] glyph_row,glyph_col;
 wire [23:0] glyph_ink,glyph_background;wire glyph_de;
 generate if(PIPELINED)begin:stage
  reg [7:0] character;reg [2:0] line,column;
  reg [23:0] color,background;reg enabled;
  always @(posedge pixel_clk or negedge rst_n)
   if(!rst_n)begin character<=32;line<=0;column<=0;color<=0;background<=0;enabled<=0;end
   else begin character<=ch;line<=y[3:1];column<=x[2:0];color<=ink;background<=background_rgb;enabled<=de;end
  assign glyph=character;assign glyph_row=line;assign glyph_col=column;
  assign glyph_ink=color;assign glyph_background=background;assign glyph_de=enabled;
 end else begin:combinational
  assign glyph=ch;assign glyph_row=y[3:1];assign glyph_col=x[2:0];
  assign glyph_ink=ink;assign glyph_background=background_rgb;assign glyph_de=de;
 end endgenerate
 always @*begin
  rgb=glyph_background;
  font_row=font[{glyph[6:0],glyph_row}];
  if(font_row[7-glyph_col])rgb=glyph_ink;
  if(TEST_PATTERN)case(x/(VIDEO_MODE==2?160:VIDEO_MODE==1?120:100))
   0:rgb=24'hffffff;1:rgb=24'hffff00;2:rgb=24'h00ffff;3:rgb=24'h00ff00;
   4:rgb=24'hff00ff;5:rgb=24'hff0000;6:rgb=24'h0000ff;default:rgb=0;
  endcase
  if(!(TEST_PATTERN?de:glyph_de))rgb=0;
 end
endmodule
