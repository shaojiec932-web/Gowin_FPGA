// 128-sample features. RMS is integer sqrt(mean_square), PCM counts.
// Hysteresis, minimum duration and cooldown suppress repeated triggers.
module features_event #(parameter FRAME_LOG2=7)(
 input clk,rst_n,in_valid,input signed [15:0] sample,
 input [31:0] sample_index,input [15:0] enter_level,exit_level,
 input [7:0] min_frames,cooldown_frames,
 output reg frame_valid,output reg [15:0] rms,peak,zcr,
 output reg [31:0] frame_sample,output reg event_pulse,event_active,
 output reg [31:0] event_count
);
 reg [FRAME_LOG2-1:0] n;reg [47:0] sumsq;reg [15:0] pk,zc;
 reg prev_sign;reg [7:0] duration,cooldown;wire [15:0] absx=sample[15]?(~sample+16'd1):sample;
 wire [31:0] square=$signed(sample)*$signed(sample);
 wire [47:0] sum_next=sumsq+square;
 wire [31:0] mean_square=sum_next>>FRAME_LOG2;
 wire [15:0] pkn=(absx>pk)?absx:pk;
 function [15:0] isqrt;
  input [31:0] value;reg [31:0] root,trial,remainder;integer j;
  begin
   root=0;remainder=0;
   for(j=15;j>=0;j=j-1)begin
    remainder=(remainder<<2)|((value>>(2*j))&3);trial=(root<<2)|1;
    if(remainder>=trial)begin remainder=remainder-trial;root=(root<<1)|1;end
    else root=root<<1;
   end
   isqrt=root[15:0];
  end
 endfunction
 wire [15:0] level=isqrt(mean_square);
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin
   n<=0;sumsq<=0;pk<=0;zc<=0;prev_sign<=0;rms<=0;peak<=0;zcr<=0;
   frame_valid<=0;frame_sample<=0;duration<=0;cooldown<=0;
   event_pulse<=0;event_active<=0;event_count<=0;
  end else begin
   frame_valid<=0;event_pulse<=0;
   if(in_valid)begin
    prev_sign<=sample[15];
    if(n=={FRAME_LOG2{1'b1}})begin
     frame_valid<=1;rms<=level;peak<=pkn;zcr<=zc+(prev_sign!=sample[15]);
     frame_sample<=sample_index;n<=0;sumsq<=0;pk<=0;zc<=0;
     if(cooldown!=0)cooldown<=cooldown-1'b1;
     if(event_active)begin
      if(level<=exit_level)begin event_active<=0;cooldown<=cooldown_frames;duration<=0;end
     end else if(cooldown==0)begin
      if(level>=enter_level)begin
       if(duration+9'd1>=min_frames)begin
        event_active<=1;event_pulse<=1;event_count<=event_count+1'b1;duration<=0;
       end else duration<=duration+1'b1;
      end else duration<=0;
     end
    end else begin n<=n+1'b1;sumsq<=sum_next;pk<=pkn;zc<=zc+(prev_sign!=sample[15]);end
   end
  end
endmodule
