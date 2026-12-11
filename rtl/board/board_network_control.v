// Actual-board controls with a single applied configuration. Short MODE:
// cycle filter. Hold MODE 1 s: local/remote authority. UART carries status,
// not ownership; loss of the MCU cannot stop local audio controls.
module board_network_control #(
 parameter DEBOUNCE_CYCLES=1000000,LONG_PRESS_CYCLES=50000000
)(input clk,rst_n,sample_tick,input mode_n,line_n,enc_key_n,enc_a,enc_b,
 input cmd_valid,input [7:0] cmd_addr,input [31:0] cmd_value,cmd_seq,
 output reg bypass,mic,mute,stream_enable,test_tone,remote_mode,
 output reg [1:0] preset,output reg [2:0] attenuation,
 output reg [15:0] enter_level,exit_level,output reg [7:0] min_frames,cooldown,
 output reg [31:0] config_seq,applied_seq,received_seq,output reg [7:0] config_error);
 (* ASYNC_REG="TRUE" *) reg mode1,mode2;
 reg mode_stable,mode_long;reg [31:0] debounce_count,hold_count;
 reg mode_short_press,mode_long_press;
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin mode1<=1;mode2<=1;mode_stable<=1;mode_long<=0;
   debounce_count<=0;hold_count<=0;mode_short_press<=0;mode_long_press<=0;end
  else begin
   mode1<=mode_n;mode2<=mode1;mode_short_press<=0;mode_long_press<=0;
   if(mode2==mode_stable)debounce_count<=0;
   else if(debounce_count>=DEBOUNCE_CYCLES-1)begin
    debounce_count<=0;mode_stable<=mode2;
    if(mode2)begin if(!mode_long)mode_short_press<=1;hold_count<=0;mode_long<=0;end
    else begin hold_count<=0;mode_long<=0;end
   end else debounce_count<=debounce_count+1'b1;
   if(!mode_stable&&!mode2&&!mode_long)begin
    if(hold_count>=LONG_PRESS_CYCLES-1)begin mode_long<=1;mode_long_press<=1;end
    else hold_count<=hold_count+1'b1;
   end
  end
 wire line_press,key_press;wire signed [1:0] delta;
 button_pulse #(.DEBOUNCE_CYCLES(DEBOUNCE_CYCLES)) lb(clk,rst_n,line_n,line_press);
 button_pulse #(.DEBOUNCE_CYCLES(DEBOUNCE_CYCLES)) kb(clk,rst_n,enc_key_n,key_press);
 (* ASYNC_REG="TRUE" *) reg [1:0] enc1,enc2;
 reg [1:0] enc_stable;reg [31:0] enc_count;
 localparam ENC_STABLE_CYCLES=DEBOUNCE_CYCLES<50?2:DEBOUNCE_CYCLES/20;
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin enc1<=3;enc2<=3;enc_stable<=3;enc_count<=0;end
  else begin
   enc1<={enc_a,enc_b};enc2<=enc1;
   if(enc2==enc_stable)enc_count<=0;
   else if(enc_count>=ENC_STABLE_CYCLES-1)begin enc_stable<=enc2;enc_count<=0;end
   else enc_count<=enc_count+1'b1;
  end
 quadrature_encoder encoder(clk,rst_n,enc_stable[1],enc_stable[0],delta);
 reg signed [3:0] quarter_steps;
 reg [31:0] shadow[0:6];reg shadow_remote,pending,pending_remote;reg [31:0] pending_seq;
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin
   shadow[0]<=9;shadow[1]<=0;shadow[2]<=0;shadow[3]<=12000;shadow[4]<=8000;shadow[5]<=2;shadow[6]<=10;
   bypass<=1;mic<=0;mute<=0;stream_enable<=1;test_tone<=0;remote_mode<=0;shadow_remote<=0;
   preset<=0;attenuation<=0;enter_level<=12000;exit_level<=8000;min_frames<=2;cooldown<=10;
   pending<=0;pending_remote<=0;pending_seq<=0;config_seq<=0;applied_seq<=0;received_seq<=0;
   config_error<=0;quarter_steps<=0;
  end else begin
   if(sample_tick&&pending)begin
    {test_tone,stream_enable,mic,mute,bypass}<=shadow[0][4:0];
    preset<=shadow[1][1:0];attenuation<=shadow[2][2:0];remote_mode<=shadow_remote;
    enter_level<=shadow[3][15:0];exit_level<=shadow[4][15:0];
    min_frames<=shadow[5][7:0];cooldown<=shadow[6][7:0];
    pending<=0;config_seq<=config_seq+1'b1;
    if(pending_remote)applied_seq<=pending_seq;
   end
   if(!remote_mode)begin
    if(mode_short_press)begin
     if(shadow[0][0])begin shadow[0][0]<=0;shadow[1]<=0;end
     else if(shadow[1]==2)shadow[0][0]<=1;
     else shadow[1]<=shadow[1]+1'b1;
     pending<=1;pending_remote<=0;
    end
    if(line_press)begin shadow[0][2]<=~shadow[0][2];pending<=1;pending_remote<=0;end
    if(key_press)begin shadow[0][1]<=~shadow[0][1];pending<=1;pending_remote<=0;end
    if(delta!=0)begin
     if(delta>0&&quarter_steps==3)begin
      quarter_steps<=0;if(shadow[2]<7)begin shadow[2]<=shadow[2]+1'b1;pending<=1;pending_remote<=0;end
     end else if(delta<0&&quarter_steps==-3)begin
      quarter_steps<=0;if(shadow[2]>0)begin shadow[2]<=shadow[2]-1'b1;pending<=1;pending_remote<=0;end
     end else quarter_steps<=quarter_steps+{{2{delta[1]}},delta};
    end
   end else quarter_steps<=0;
   if(cmd_valid)begin
    received_seq<=cmd_seq;
    if(!remote_mode)config_error<=4; // Local authority; no silent dropped command.
    else if(pending)config_error<=3;
    else if(cmd_addr<=6)begin
     if((cmd_addr==0&&cmd_value<=31)||(cmd_addr==1&&cmd_value<=2)||
        (cmd_addr==2&&cmd_value<=7)||((cmd_addr==3||cmd_addr==4)&&cmd_value<=32768)||
        (cmd_addr==5&&cmd_value>=1&&cmd_value<=255)||(cmd_addr==6&&cmd_value<=255))begin
      shadow[cmd_addr]<=cmd_value;config_error<=0;
     end else config_error<=1;
    end else if(cmd_addr==8'h7f&&cmd_value==32'ha55a)begin
     if(shadow[3]>shadow[4])begin pending<=1;pending_remote<=1;pending_seq<=cmd_seq;config_error<=0;end
     else config_error<=2;
    end else config_error<=1;
   end
   // Discard uncommitted remote edits when changing authority. Only the
   // currently applied values survive; the switch itself is sample-atomic.
   if(mode_long_press)begin
    shadow_remote<=~remote_mode;pending<=1;pending_remote<=0;config_error<=0;quarter_steps<=0;
    shadow[0]<={27'd0,test_tone,stream_enable,mic,mute,bypass};
    shadow[1]<={30'd0,preset};shadow[2]<={29'd0,attenuation};
    shadow[3]<={16'd0,enter_level};shadow[4]<={16'd0,exit_level};
    shadow[5]<={24'd0,min_frames};shadow[6]<={24'd0,cooldown};
   end
  end
endmodule
