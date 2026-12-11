// Same 128-sample measurements as features_event, with a 16-cycle integer
// square root instead of a long combinational cascade. Maximum input rate:
// one sample/clock with FRAME_LOG2>=5. Parameter changes latch at frame end.
module features_event_seq #(parameter FRAME_LOG2=7)(
 input clk,rst_n,in_valid,input signed [15:0] sample,
 input [31:0] sample_index,input [15:0] enter_level,exit_level,
 input [7:0] min_frames,cooldown_frames,
 output reg frame_valid,output reg [15:0] rms,peak,zcr,
 output reg [31:0] frame_sample,output reg event_pulse,event_active,
 output reg [31:0] event_count);
 reg [FRAME_LOG2-1:0] n;reg [47:0] sumsq;reg [15:0] pk,zc;reg prev_sign;
 wire [15:0] absx=sample[15]?(~sample+16'd1):sample;
 wire [31:0] square=$signed(sample)*$signed(sample);
 wire [47:0] sum_next=sumsq+square;
 wire [15:0] pkn=absx>pk?absx:pk;
 reg busy;reg [3:0] step;reg [31:0] radicand;reg [17:0] remainder;
 reg [15:0] root,hold_peak,hold_zcr;reg [31:0] hold_sample;
 reg [15:0] enter_latched,exit_latched;reg [7:0] min_latched,cool_latched,duration,cooldown;
 wire [17:0] shifted_remainder={remainder[15:0],radicand[31:30]};
 wire [17:0] trial={root,2'b01};
 wire take_bit=shifted_remainder>=trial;
 wire [15:0] next_root={root[14:0],take_bit};
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin
   n<=0;sumsq<=0;pk<=0;zc<=0;prev_sign<=0;busy<=0;step<=0;radicand<=0;
   remainder<=0;root<=0;hold_peak<=0;hold_zcr<=0;hold_sample<=0;
   enter_latched<=0;exit_latched<=0;min_latched<=0;cool_latched<=0;
   duration<=0;cooldown<=0;frame_valid<=0;rms<=0;peak<=0;zcr<=0;frame_sample<=0;
   event_pulse<=0;event_active<=0;event_count<=0;
  end else begin
   frame_valid<=0;event_pulse<=0;
   if(in_valid)begin
    prev_sign<=sample[15];
    if(&n)begin
     n<=0;sumsq<=0;pk<=0;zc<=0;
     busy<=1;step<=0;radicand<=sum_next>>FRAME_LOG2;remainder<=0;root<=0;
     hold_peak<=pkn;hold_zcr<=zc+(prev_sign!=sample[15]);hold_sample<=sample_index;
     enter_latched<=enter_level;exit_latched<=exit_level;min_latched<=min_frames;cool_latched<=cooldown_frames;
    end else begin n<=n+1'b1;sumsq<=sum_next;pk<=pkn;zc<=zc+(prev_sign!=sample[15]);end
   end
   if(busy)begin
    radicand<=radicand<<2;remainder<=take_bit?shifted_remainder-trial:shifted_remainder;
    root<=next_root;step<=step+1'b1;
    if(step==15)begin
     busy<=0;frame_valid<=1;rms<=next_root;peak<=hold_peak;zcr<=hold_zcr;frame_sample<=hold_sample;
     if(cooldown!=0)cooldown<=cooldown-1'b1;
     if(event_active)begin
      if(next_root<=exit_latched)begin event_active<=0;cooldown<=cool_latched;duration<=0;end
     end else if(cooldown==0)begin
      if(next_root>=enter_latched)begin
       if(duration+9'd1>=min_latched)begin event_active<=1;event_pulse<=1;event_count<=event_count+1'b1;duration<=0;end
       else duration<=duration+1'b1;
      end else duration<=0;
     end
    end
   end
  end
endmodule
