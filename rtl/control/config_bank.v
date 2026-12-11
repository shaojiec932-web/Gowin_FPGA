// All controls are in the system clock domain; commit at next sample boundary.
module config_bank(input clk,rst_n,sample_tick,mode_press,mic_press,encoder_press,
 input signed [1:0] encoder_delta,input cmd_valid,input [7:0] cmd_addr,
 input [31:0] cmd_value,cmd_seq,
 output reg bypass,mute,mic,stream_enable,test_tone,
 output reg [1:0] preset,output reg [2:0] attenuation,
 output reg [15:0] enter_level,exit_level,output reg [7:0] min_frames,cooldown,
 output reg [31:0] applied_seq,received_seq,output reg [7:0] config_error);
 reg [31:0] shadow[0:6];reg pending;reg [31:0] pending_seq;integer i;
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin
   shadow[0]<=9;shadow[1]<=0;shadow[2]<=0;shadow[3]<=12000;shadow[4]<=8000;shadow[5]<=2;shadow[6]<=10;
   bypass<=1;mute<=0;mic<=0;stream_enable<=1;test_tone<=0;preset<=0;attenuation<=0;
   enter_level<=12000;exit_level<=8000;min_frames<=2;cooldown<=10;
   applied_seq<=0;received_seq<=0;config_error<=0;pending<=0;pending_seq<=0;
  end else begin
   if(sample_tick&&pending)begin
    {test_tone,stream_enable,mic,mute,bypass}<=shadow[0][4:0];preset<=shadow[1][1:0];attenuation<=shadow[2][2:0];
    enter_level<=shadow[3][15:0];exit_level<=shadow[4][15:0];min_frames<=shadow[5][7:0];cooldown<=shadow[6][7:0];
    applied_seq<=pending_seq;pending<=0;
   end
   if(mode_press)begin shadow[0][3]<=~shadow[0][3];pending<=1;pending_seq<=applied_seq+1'b1;end
   if(mic_press)begin shadow[0][2]<=~shadow[0][2];pending<=1;pending_seq<=applied_seq+1'b1;end
   if(encoder_press)begin shadow[0][0]<=~shadow[0][0];pending<=1;pending_seq<=applied_seq+1'b1;end
   if(encoder_delta!=0)begin
    if(encoder_delta>0&&shadow[2]<7)shadow[2]<=shadow[2]+1'b1;
    if(encoder_delta<0&&shadow[2]>0)shadow[2]<=shadow[2]-1'b1;
    pending<=1;pending_seq<=applied_seq+1'b1;
   end
   if(cmd_valid)begin
    received_seq<=cmd_seq;
    // Do not alter a pending batch: sender retries after observing applied_seq.
    if(pending)config_error<=3;
    else if(cmd_addr<=6)begin
     if((cmd_addr==0&&cmd_value<=31)||(cmd_addr==1&&cmd_value<=2)||
        (cmd_addr==2&&cmd_value<=7)||((cmd_addr==3||cmd_addr==4)&&cmd_value<=32768)||
        (cmd_addr==5&&cmd_value>=1&&cmd_value<=255)||(cmd_addr==6&&cmd_value<=255))begin
      shadow[cmd_addr]<=cmd_value;config_error<=0;
     end else config_error<=1;
    end else if(cmd_addr==8'h7f&&cmd_value==32'h0000a55a)begin
     if(shadow[3]>shadow[4])begin pending<=1;pending_seq<=cmd_seq;config_error<=0;end
     else config_error<=2;
    end else config_error<=1;
   end
  end
endmodule
