// Local controls are diagnostic functions; no network/charger control.
// MODE cycles bypass/low/high/band, LINE toggles the real analog mux,
// encoder press toggles mute and rotation adjusts attenuation.
module board_audio_control #(parameter DEBOUNCE_CYCLES=1000000)(
 input clk,rst_n,sample_tick,input mode_n,line_n,enc_key_n,enc_a,enc_b,
 output reg bypass,mic,mute,output reg [1:0] preset,
 output reg [2:0] attenuation,output reg [31:0] config_seq,output reg encoder_step_pulse);
 wire mode_press,line_press,key_press;wire signed [1:0] delta;
 button_pulse #(.DEBOUNCE_CYCLES(DEBOUNCE_CYCLES)) mb(clk,rst_n,mode_n,mode_press);
 button_pulse #(.DEBOUNCE_CYCLES(DEBOUNCE_CYCLES)) lb(clk,rst_n,line_n,line_press);
 button_pulse #(.DEBOUNCE_CYCLES(DEBOUNCE_CYCLES)) kb(clk,rst_n,enc_key_n,key_press);
 // Require both quadrature inputs to remain unchanged for 1 ms. The
 // previous decoder sees stable states, suppressing contact-bounce steps.
 reg [1:0] enc1,enc2,enc_stable;reg [15:0] enc_count;
 localparam ENC_STABLE_CYCLES=DEBOUNCE_CYCLES<50?2:DEBOUNCE_CYCLES/20;
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin enc1<=2'b11;enc2<=2'b11;enc_stable<=2'b11;enc_count<=0;end
  else begin
   enc1<={enc_a,enc_b};enc2<=enc1;
   if(enc2==enc_stable)enc_count<=0;
   else if(enc_count>=ENC_STABLE_CYCLES-1)begin enc_stable<=enc2;enc_count<=0;end
   else enc_count<=enc_count+1'b1;
  end
 quadrature_encoder encoder(clk,rst_n,enc_stable[1],enc_stable[0],delta);
 reg [1:0] shadow_mode;reg shadow_mic,shadow_mute,pending;
 reg [2:0] shadow_att;reg signed [3:0] quarter_steps;
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin
   bypass<=1;mic<=0;mute<=0;preset<=0;attenuation<=0;config_seq<=0;
   encoder_step_pulse<=0;shadow_mode<=0;shadow_mic<=0;shadow_mute<=0;shadow_att<=0;pending<=0;quarter_steps<=0;
  end else begin
   encoder_step_pulse<=0;
   if(sample_tick&&pending)begin
    bypass<=shadow_mode==0;preset<=shadow_mode==0?0:shadow_mode-1'b1;
    mic<=shadow_mic;mute<=shadow_mute;attenuation<=shadow_att;
    config_seq<=config_seq+1'b1;pending<=0;
   end
   if(mode_press)begin shadow_mode<=shadow_mode+1'b1;pending<=1;end
   if(line_press)begin shadow_mic<=~shadow_mic;pending<=1;end
   if(key_press)begin shadow_mute<=~shadow_mute;pending<=1;end
   if(delta!=0)begin
    if(delta>0&&quarter_steps==3)begin
     quarter_steps<=0;encoder_step_pulse<=1;if(shadow_att<7)begin shadow_att<=shadow_att+1'b1;pending<=1;end
    end else if(delta<0&&quarter_steps==-3)begin
     quarter_steps<=0;encoder_step_pulse<=1;if(shadow_att>0)begin shadow_att<=shadow_att-1'b1;pending<=1;end
    end else quarter_steps<=quarter_steps+{{2{delta[1]}},delta};
   end
  end
endmodule
