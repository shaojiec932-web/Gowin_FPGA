// Two dual-clock RAM banks with exclusive ownership. Source freezes a complete
// snapshot until the pixel domain swaps banks DURING vertical blank and ACKs.
// Display backpressure only discards display updates; it never stalls audio.
module audio_display_cdc #(parameter integer WAVE_SAMPLES_PER_POINT=1,
 parameter integer ROLLING_WAVE=0,parameter integer WAVE_BITS=8,
 parameter integer MIN_MAX=0,parameter integer AVERAGE=0,parameter integer DYNAMIC_GROUP=0,
 parameter integer SMOOTH_SPECTRUM=0,parameter integer HOLD_CONTROL=0)(input sys_clk,sys_rst_n,
 input sample_valid,input signed [15:0] sample,
 input bin_valid,input [9:0] bin_index,input [31:0] bin_power,
 input pixel_clk,pixel_rst_n,frame_blank,
 input [8:0] wave_addr,input [6:0] spectrum_addr,
 output reg signed [WAVE_BITS-1:0] wave_data,output reg [7:0] spectrum_data,
 output reg snapshot_valid,output reg [31:0] dropped_spectra,input [2:0] wave_period_select,
 input snapshot_hold);
 reg signed [WAVE_BITS-1:0] wave_ram[0:1023];reg [7:0] spectrum_ram[0:255];
 // Bars without a representable FFT bin in the 20 Hz..20 kHz map stay empty.
 localparam [127:0] SPECTRUM_BIN_MASK=128'hfffffffffffffffad6c4920410008000;
 reg write_bank,read_bank,request,ack,outstanding;
 (* ASYNC_REG="TRUE" *) reg a1,a2,r1,r2;
 reg [8:0] wave_count;reg wave_done,fft_done,fft_capture;
 localparam integer GROUP_SIZE=WAVE_SAMPLES_PER_POINT<1?1:WAVE_SAMPLES_PER_POINT;
 reg [15:0] selected_group_size;
 always @* begin
  case(wave_period_select)
   0:selected_group_size=16'd2;1:selected_group_size=16'd4;
   2:selected_group_size=16'd8;3:selected_group_size=16'd16;
   4:selected_group_size=16'd32;5:selected_group_size=16'd64;
   6:selected_group_size=16'd128;default:selected_group_size=16'd256;
  endcase
 end
 wire [15:0] group_size=DYNAMIC_GROUP?selected_group_size:GROUP_SIZE;
 reg [15:0] wave_group_count;
 reg signed [15:0] wave_peak;
 reg signed [15:0] wave_min,wave_max;
 reg signed [31:0] wave_sum;
 wire signed [31:0] sum_with_sample=wave_sum+$signed({{16{sample[15]}},sample});
 wire signed [31:0] group_average=DYNAMIC_GROUP?
   (sum_with_sample>>>(wave_period_select+1'b1)):sum_with_sample/GROUP_SIZE;
 wire [15:0] sample_abs=sample[15]?(~sample+16'd1):sample;
 wire [15:0] peak_abs=wave_peak[15]?(~wave_peak+16'd1):wave_peak;
 wire signed [15:0] selected_peak=sample_abs>=peak_abs?sample:wave_peak;
 wire signed [15:0] selected_min=wave_group_count==0||sample<wave_min?sample:wave_min;
 wire signed [15:0] selected_max=wave_group_count==0||sample>wave_max?sample:wave_max;
 // Optional packed signed extrema retain both polarities in each time bin.
 // A single absolute peak can turn a steady sine into a flat positive trace.
 wire signed [WAVE_BITS-1:0] peak_for_display=MIN_MAX?{selected_max,selected_min}:
   AVERAGE?(WAVE_BITS==16?group_average[15:0]:(group_average>>>8)):
   WAVE_BITS==16?selected_peak:(selected_peak>>>8);
 wire wave_write=sample_valid&&!wave_done&&wave_group_count>=(group_size-16'd1);
 // Rolling history is independent of display-bank ownership. Copy a frozen
 // chronological view into the free display bank; capture continues while
 // the pixel domain owns the previous snapshot. Thus a 503 ms span does not
 // require waiting 503 ms between display updates.
 reg signed [WAVE_BITS-1:0] history[0:511];reg signed [WAVE_BITS-1:0] history_q;
 reg [8:0] history_head,copy_base,copy_index,copy_destination;
 reg [9:0] history_count;
 reg history_written,copy_active,copy_valid;
 reg hold_q;reg [2:0] period_q;
 wire hold_active=HOLD_CONTROL?snapshot_hold:1'b0;
 wire period_changed=HOLD_CONTROL&&hold_active&&(wave_period_select!=period_q);
 wire history_commit=ROLLING_WAVE&&sample_valid&&wave_group_count>=(group_size-16'd1);
 wire copy_start=ROLLING_WAVE&&history_count==512&&history_written&&!history_commit&&
                 !hold_active&&
                 !outstanding&&!wave_done&&!copy_active&&!copy_valid;
 wire copy_read=copy_start||copy_active;
 wire [8:0] history_address=copy_start?history_head:copy_base+copy_index;
 wire [8:0] copy_read_destination=copy_start?9'd0:copy_index;
 always @(posedge sys_clk or negedge sys_rst_n)
  if(!sys_rst_n)begin
   history_head<=0;history_count<=0;history_written<=0;
   copy_base<=0;copy_index<=0;copy_destination<=0;copy_active<=0;copy_valid<=0;
  end else begin
   if(period_changed)begin
    history_head<=0;history_count<=0;history_written<=0;
    copy_base<=0;copy_index<=0;copy_destination<=0;copy_active<=0;copy_valid<=0;
   end else begin
    history_written<=history_commit;
    if(history_commit)begin
     history_head<=history_head+1'b1;
     if(history_count<512)history_count<=history_count+1'b1;
    end
    copy_valid<=copy_read;
    if(copy_read)copy_destination<=copy_read_destination;
    // Start immediately after a history write and read the oldest entry on
    // this edge. Subsequent history writes cannot overtake one read/clock.
    if(copy_start)begin copy_base<=history_head;copy_index<=1;copy_active<=1;end
    else if(copy_active)begin
     if(copy_index==511)copy_active<=0;else copy_index<=copy_index+1'b1;
    end
   end
  end
 reg [31:0] group_max;
 wire [31:0] current_max=bin_index[1:0]==0?bin_power:((bin_power>group_max)?bin_power:group_max);
 function [7:0] height;input [31:0] power;integer i;
  begin height=0;for(i=0;i<32;i=i+1)if(power[i])height=(i+1)*6;end
 endfunction
 wire spectrum_write;wire [6:0] spectrum_write_index;wire [7:0] spectrum_write_height;
 generate if(SMOOTH_SPECTRUM)begin:stable_spectrum
  wire bar_valid;wire [6:0] bar_index;wire [7:0] bar_height;
  spectrum_log_smoother bars(sys_clk,sys_rst_n,bin_valid,bin_index,bin_power,
   bar_valid,bar_index,bar_height);
  assign spectrum_write=bar_valid&&fft_capture&&!outstanding;
  assign spectrum_write_index=bar_index;
  assign spectrum_write_height=bar_height;
 end else begin:legacy_spectrum
  assign spectrum_write=bin_valid&&fft_capture&&bin_index<512&&bin_index[1:0]==3;
  assign spectrum_write_index=bin_index[8:2];
  assign spectrum_write_height=height(current_max);
 end endgenerate
 // No array reset: permits EBR inference. snapshot_valid masks unread RAM.
 always @(posedge sys_clk)begin
  if(sys_rst_n&&history_commit)history[history_head]<=peak_for_display;
  if(sys_rst_n&&copy_read)history_q<=history[history_address];
  if(sys_rst_n&&!outstanding)begin
   // Preserve impulses within each time bin; plain sample skipping can miss
   // claps or alias a periodic input into an apparently flat line.
   if(ROLLING_WAVE)begin
    if(copy_valid)wave_ram[{write_bank,copy_destination}]<=history_q;
   end else if(wave_write)wave_ram[{write_bank,wave_count}]<=peak_for_display;
   if(spectrum_write)begin
    spectrum_ram[{write_bank,spectrum_write_index}]<=spectrum_write_height;
   end
  end
 end
 always @(posedge pixel_clk)begin
  wave_data<=wave_ram[{read_bank,wave_addr}];
  // FFT output always visits every mapped bin; unresolvable gaps stay zero.
  spectrum_data<=SPECTRUM_BIN_MASK[spectrum_addr]?
                 spectrum_ram[{read_bank,spectrum_addr}]:8'd0;
 end
 always @(posedge sys_clk or negedge sys_rst_n)
  if(!sys_rst_n)begin
   a1<=0;a2<=0;write_bank<=1;request<=0;outstanding<=0;
   wave_count<=0;wave_done<=0;fft_done<=0;fft_capture<=0;group_max<=0;dropped_spectra<=0;
   wave_group_count<=0;wave_peak<=0;wave_min<=0;wave_max<=0;wave_sum<=0;
   hold_q<=0;period_q<=0;
  end else begin
   hold_q<=hold_active;period_q<=wave_period_select;
   if(sample_valid)begin
    wave_min<=selected_min;wave_max<=selected_max;
    wave_sum<=wave_group_count>=(group_size-16'd1)?32'sd0:sum_with_sample;
   end
   a1<=ack;a2<=a1;
   if(ROLLING_WAVE&&sample_valid)begin
    if(history_commit)begin wave_group_count<=0;wave_peak<=0;end
    else begin wave_group_count<=wave_group_count+1'b1;wave_peak<=selected_peak;end
   end
   if(!hold_active&&bin_valid&&bin_index==0&&(outstanding||fft_done))dropped_spectra<=dropped_spectra+1'b1;
   if(outstanding)begin
    if(a2==request)begin
     outstanding<=0;write_bank<=~write_bank;wave_count<=0;wave_done<=0;fft_done<=0;fft_capture<=0;
     if(!ROLLING_WAVE)begin wave_group_count<=0;wave_peak<=0;wave_sum<=0;end
    end
   end else if(wave_done&&fft_done&&!hold_active)begin request<=~request;outstanding<=1;end
   else if(!hold_active)begin
    if(ROLLING_WAVE)begin
     if(copy_valid&&copy_destination==511)wave_done<=1;
    end else if(sample_valid&&!wave_done)begin
     if(wave_write)begin
      wave_group_count<=0;wave_peak<=0;
      if(wave_count==511)wave_done<=1;else wave_count<=wave_count+1'b1;
     end else begin wave_group_count<=wave_group_count+1'b1;wave_peak<=selected_peak;end
    end
    if(bin_valid&&!fft_done)begin
     if(bin_index==0)begin fft_capture<=1;group_max<=bin_power;end
     else if(fft_capture)begin
      group_max<=current_max;
      if(bin_index==512)begin fft_done<=1;fft_capture<=0;end
     end
    end
   end
   if(HOLD_CONTROL&&hold_active&&!hold_q)begin
    wave_done<=0;fft_done<=0;fft_capture<=0;
   end
   if(HOLD_CONTROL&&!hold_active&&hold_q)begin
    wave_done<=0;fft_done<=0;fft_capture<=0;
   end
   if(period_changed)begin
    wave_group_count<=0;wave_peak<=0;wave_min<=0;wave_max<=0;wave_sum<=0;
    wave_done<=0;fft_done<=0;fft_capture<=0;group_max<=0;
   end
  end
 always @(posedge pixel_clk or negedge pixel_rst_n)
  if(!pixel_rst_n)begin r1<=0;r2<=0;ack<=0;read_bank<=0;snapshot_valid<=0;end
  else begin
   r1<=request;r2<=r1;
   if(frame_blank&&r2!=ack)begin read_bank<=r2;ack<=r2;snapshot_valid<=1;end
  end
endmodule

// Presentation only: 4-bin maxima -> fractional log2 height -> frame smoothing.
// Power <=4 is below the display range; 4 subpixel units are not drawn.
// A full-scale on-bin sine with the FFT's Hann window is about power 2^26:
// it maps to 192 pixels; the lower bound is about -72 dB relative to that tone.
// Raw bin powers, PCM, event detection and network telemetry are untouched.
module spectrum_bar_smoother(input clk,rst_n,bin_valid,
 input [9:0] bin_index,input [31:0] bin_power,
 output reg bar_valid,output reg [6:0] bar_index,output reg [7:0] bar_height);
 reg [31:0] group_peak;
 wire [31:0] peak=bin_index[1:0]==0?bin_power:
                  bin_power>group_peak?bin_power:group_peak;
 reg [7:0] history[0:127];reg [127:0] seen;
 reg [7:0] previous,target_q;reg target_valid;reg [6:0] target_index;
 function [7:0] log_height;input [31:0] power;integer i,value;
  begin
   value=0;
   for(i=2;i<32;i=i+1)if(power[i])begin
    if(i==2)value=(power[1:0]<<1);
    else value=(i-2)*8+((power>>(i-3))&7);
   end
   log_height=power<=4?8'd0:value>208?8'd208:value;
  end
 endfunction
 wire [8:0] rise={1'b0,target_q}-{1'b0,previous};
 wire [8:0] fall={1'b0,previous}-{1'b0,target_q};
 reg [7:0] smoothed;
 always @*begin
  smoothed=previous;
  if(target_q>previous+9'd1)smoothed=previous+((rise+1'b1)>>1);
  else if(target_q<previous&&(target_q==0||fall>1))
   smoothed=previous-((fall+9'd3)>>2);
 end
 // No array reset: infer a small RAM. The seen bitmap masks stale RAM both
 // at cold start and after reset. Read at the first bin, write after the last.
 always @(posedge clk)begin
  if(bin_valid&&bin_index<512&&bin_index[1:0]==0)
   previous<=seen[bin_index[8:2]]?history[bin_index[8:2]]:8'd0;
  if(rst_n&&target_valid)history[target_index]<=smoothed;
 end
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin
   group_peak<=0;seen<=0;target_q<=0;target_valid<=0;target_index<=0;
   bar_valid<=0;bar_index<=0;bar_height<=0;
  end else begin
   target_valid<=bin_valid&&bin_index<512&&bin_index[1:0]==3;
   bar_valid<=target_valid;
   if(bin_valid&&bin_index<512)begin
    group_peak<=peak;
    if(bin_index[1:0]==3)begin target_q<=log_height(peak);target_index<=bin_index[8:2];end
   end
   if(target_valid)begin
    seen[target_index]<=1;bar_index<=target_index;
    bar_height<=smoothed<4?8'd0:smoothed;
   end
  end
endmodule

// Maps FFT bins 1..419 (47.68 Hz resolution) to a 20 Hz..20 kHz log axis.
// Empty display bands remain empty when the FFT has no independent bin there.
module spectrum_log_smoother(input clk,rst_n,bin_valid,
 input [9:0] bin_index,input [31:0] bin_power,
 output reg bar_valid,output reg [6:0] bar_index,output reg [7:0] bar_height);
 reg [6:0] group_bar;reg [31:0] group_peak;reg group_active;
 reg [7:0] history[0:127];reg [127:0] seen;
 function [6:0] log_bar;input [9:0] value;
  reg [3:0] exponent;reg [9:0] base_value,delta;reg [4:0] fraction;
  reg [7:0] mapped;
  begin
   if(value>=256)begin exponent=8;base_value=256;end
   else if(value>=128)begin exponent=7;base_value=128;end
   else if(value>=64)begin exponent=6;base_value=64;end
   else if(value>=32)begin exponent=5;base_value=32;end
   else if(value>=16)begin exponent=4;base_value=16;end
   else if(value>=8)begin exponent=3;base_value=8;end
   else if(value>=4)begin exponent=2;base_value=4;end
   else if(value>=2)begin exponent=1;base_value=2;end
   else begin exponent=0;base_value=1;end
   delta=value-base_value;
   if(exponent>=4)fraction=delta>>(exponent-4);
   else fraction=delta<<(4-exponent);
   mapped=8'd15+exponent*8'd13+(fraction*8'd13>>4);
   log_bar=mapped>127?7'd127:mapped[6:0];
  end
 endfunction
 function [7:0] log_height;input [31:0] power;integer i,value;
  begin
   value=0;
   for(i=2;i<32;i=i+1)if(power[i])begin
    if(i==2)value=(power[1:0]<<1);
    else value=(i-2)*8+((power>>(i-3))&7);
   end
   log_height=power<=4?8'd0:value>208?8'd208:value;
  end
 endfunction
 function [7:0] smooth_height;input [7:0] target,previous;
  reg [8:0] rise,fall;reg [7:0] result;
  begin
   result=previous;rise={1'b0,target}-{1'b0,previous};fall={1'b0,previous}-{1'b0,target};
   if(target>previous+9'd1)result=previous+((rise+1'b1)>>1);
   else if(target<previous&&(target==0||fall>1))result=previous-((fall+9'd3)>>2);
   smooth_height=result<4?8'd0:result;
  end
 endfunction
 wire [6:0] mapped_bar=log_bar(bin_index);
 wire [7:0] completed_target=log_height(group_peak);
 wire [7:0] completed_previous=seen[group_bar]?history[group_bar]:8'd0;
 wire [7:0] completed_height=smooth_height(completed_target,completed_previous);
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin
   group_bar<=0;group_peak<=0;group_active<=0;seen<=0;
   bar_valid<=0;bar_index<=0;bar_height<=0;
  end else begin
   bar_valid<=0;
   if(bin_valid)begin
    if(bin_index==0)begin group_active<=0;group_peak<=0;end
    else if(bin_index>419)begin
     if(group_active)begin
      bar_valid<=1;bar_index<=group_bar;bar_height<=completed_height;
      history[group_bar]<=completed_height;seen[group_bar]<=1;
     end
     group_active<=0;
    end else if(!group_active)begin
     group_active<=1;group_bar<=mapped_bar;group_peak<=bin_power;
    end else if(mapped_bar==group_bar)begin
     if(bin_power>group_peak)group_peak<=bin_power;
    end else begin
     bar_valid<=1;bar_index<=group_bar;bar_height<=completed_height;
     history[group_bar]<=completed_height;seen[group_bar]<=1;
     group_bar<=mapped_bar;group_peak<=bin_power;
    end
   end
  end
endmodule
