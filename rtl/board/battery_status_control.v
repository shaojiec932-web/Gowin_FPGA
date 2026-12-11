// Battery/charger indicators and local audible feedback. The MAX17048
// monitor is read-only; SOC thresholds are applied in this system-clock block.
module battery_status_control #(
 parameter integer CLK_HZ=50000000,
 parameter integer LOW_SOC_PERCENT=15,
 parameter integer RECOVERY_HYSTERESIS_PERCENT=3,
 parameter integer LOW_ALERT_MS=2000,
 parameter integer ENCODER_BEEP_MS=55,
 parameter integer BUZZER_HZ=2200,
 parameter integer CHARGE_BLINK_HALF_PERIOD=CLK_HZ/2
)(
 input clk,rst_n,
 input dc_present_n_i,chg_stat_n_i,pwr_good_i,
 input battery_valid_i,input [15:0] battery_soc_i,
 input encoder_detent_i,encoder_key_press_i,
 output wire battery_low_o,charging_o,
 output wire bat_low_led_n_o,charge_led_n_o,
 output reg buzzer_o
);
 localparam [15:0] LOW_SOC_Q8=LOW_SOC_PERCENT*256;
 localparam [15:0] RECOVERY_SOC_Q8=(LOW_SOC_PERCENT+RECOVERY_HYSTERESIS_PERCENT)*256;
 localparam [31:0] LOW_ALERT_CYCLES=(CLK_HZ/1000)*LOW_ALERT_MS;
 localparam [31:0] ENCODER_BEEP_CYCLES=(CLK_HZ/1000)*ENCODER_BEEP_MS;
 localparam [31:0] TONE_HALF_PERIOD=CLK_HZ/(2*BUZZER_HZ);

 (* ASYNC_REG="TRUE" *) reg dc_meta,dc_sync;
 (* ASYNC_REG="TRUE" *) reg chg_meta,chg_sync;
 (* ASYNC_REG="TRUE" *) reg pgood_meta,pgood_sync;
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin
   dc_meta<=1;dc_sync<=1;chg_meta<=1;chg_sync<=1;
   pgood_meta<=0;pgood_sync<=0;
  end else begin
   dc_meta<=dc_present_n_i;dc_sync<=dc_meta;
   chg_meta<=chg_stat_n_i;chg_sync<=chg_meta;
   pgood_meta<=pwr_good_i;pgood_sync<=pgood_meta;
  end

 wire charging=(!dc_sync)&&pgood_sync&&(!chg_sync);
 wire soc_low=battery_soc_i<LOW_SOC_Q8;
 wire soc_recovered=battery_soc_i>=RECOVERY_SOC_Q8;
 reg [31:0] blink_count;
 reg blink_phase;
 reg low_latched,low_alert_active;
 reg [31:0] low_alert_count;
 reg [31:0] encoder_beep_count;
 reg [31:0] tone_count;
 reg tone_phase;
 wire low_start=battery_valid_i&&soc_low&&!low_latched&&!low_alert_active;

 assign charging_o=charging;
 assign battery_low_o=!battery_valid_i||soc_low;
 assign bat_low_led_n_o=!battery_low_o;
 assign charge_led_n_o=charging?~blink_phase:1'b1;

 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin blink_count<=0;blink_phase<=0;end
  else if(!charging)begin blink_count<=0;blink_phase<=0;end
  else if(blink_count>=CHARGE_BLINK_HALF_PERIOD-1)begin
   blink_count<=0;blink_phase<=~blink_phase;
  end else blink_count<=blink_count+1'b1;

 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin low_latched<=0;low_alert_active<=0;low_alert_count<=0;end
  else begin
   if(!battery_valid_i||soc_recovered)low_latched<=0;
   else if(low_start)low_latched<=1;

   if(!battery_valid_i)begin low_alert_active<=0;low_alert_count<=0;end
   else if(low_alert_active&&encoder_key_press_i)begin
    low_alert_active<=0;low_alert_count<=0;
   end else if(low_alert_active)begin
    if(low_alert_count<=1)begin low_alert_active<=0;low_alert_count<=0;end
    else low_alert_count<=low_alert_count-1'b1;
   end else if(low_start)begin
    low_alert_active<=1;low_alert_count<=LOW_ALERT_CYCLES;
   end
  end

 always @(posedge clk or negedge rst_n)
  if(!rst_n)encoder_beep_count<=0;
  else if(low_alert_active||low_start)encoder_beep_count<=0;
  else if(encoder_detent_i)encoder_beep_count<=ENCODER_BEEP_CYCLES;
  else if(encoder_beep_count!=0)encoder_beep_count<=encoder_beep_count-1'b1;

 wire tone_enable=low_alert_active||(encoder_beep_count!=0);
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin tone_count<=0;tone_phase<=0;buzzer_o<=0;end
  else if(tone_enable)begin
   if(tone_count>=TONE_HALF_PERIOD-1)begin tone_count<=0;tone_phase<=~tone_phase;end
   else tone_count<=tone_count+1'b1;
   buzzer_o<=tone_phase;
  end else begin tone_count<=0;tone_phase<=0;buzzer_o<=0;end
endmodule
