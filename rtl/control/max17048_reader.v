// Read-only MAX17048 VCELL/SOC at address 0x36. No charger/power-path control.
// Open-drain SCL/SDA, ACK checking, bounded clock-stretch wait, ~1 Hz poll.
module max17048_reader #(parameter CLK_HZ=27000000,I2C_HZ=100000)(
 input clk,rst_n,inout scl,sda,output reg valid,output reg [15:0] vcell,soc,
 output reg [31:0] errors);
 localparam QUARTER=CLK_HZ/(I2C_HZ*4);
 reg scl_low,sda_low;assign scl=scl_low?1'b0:1'bz;assign sda=sda_low?1'b0:1'bz;
 (* ASYNC_REG="TRUE" *) reg scl_meta,scl_sync,sda_meta,sda_sync;
 reg [5:0] st;reg [31:0] div,poll,timer;reg [7:0] tx;reg [2:0] bitno;
 reg [1:0] byte_index;reg reading_soc,second_byte,ack_bad;reg [15:0] result;
 wire tick=(div>=QUARTER-1);
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin
   scl_low<=0;sda_low<=0;st<=0;div<=0;poll<=0;timer<=0;tx<=0;bitno<=7;
   scl_meta<=1;scl_sync<=1;sda_meta<=1;sda_sync<=1;
   byte_index<=0;reading_soc<=0;second_byte<=0;ack_bad<=0;result<=0;
   valid<=0;vcell<=0;soc<=16'hffff;errors<=0;
  end else begin
   scl_meta<=scl;scl_sync<=scl_meta;sda_meta<=sda;sda_sync<=sda_meta;
   if(tick)div<=0;else div<=div+1'b1;
   if(st!=0)timer<=timer+1'b1;else timer<=0;
   if(timer>=CLK_HZ/50)begin
    st<=0;scl_low<=0;sda_low<=0;valid<=0;errors<=errors+1'b1;poll<=0;reading_soc<=0;
   end else if(st==0)begin
    if(poll>=CLK_HZ-1)begin poll<=0;st<=1;sda_low<=0;scl_low<=0;end else poll<=poll+1'b1;
   end else if(tick)case(st)
    1:if(scl_sync&&sda_sync)begin sda_low<=1;st<=2;byte_index<=0;tx<=8'h6c;bitno<=7;end
    2:begin scl_low<=1;st<=3;end
    3:begin sda_low<=!tx[bitno];st<=4;end
    4:begin scl_low<=0;st<=5;end
    5:if(scl_sync)st<=6;
    6:begin scl_low<=1;if(bitno==0)st<=7;else begin bitno<=bitno-1'b1;st<=3;end end
    7:begin sda_low<=0;st<=8;end
    8:begin scl_low<=0;st<=9;end
    9:if(scl_sync)begin ack_bad<=sda_sync;st<=10;end
    10:begin
     scl_low<=1;
     if(ack_bad)begin st<=30;valid<=0;errors<=errors+1'b1;end
     else if(byte_index==0)begin byte_index<=1;tx<=reading_soc?8'h04:8'h02;bitno<=7;st<=3;end
     else if(byte_index==1)st<=11;
     else begin second_byte<=0;result<=0;bitno<=7;st<=20;end
    end
    11:begin sda_low<=0;st<=12;end
    12:begin scl_low<=0;st<=13;end
    13:if(scl_sync)begin sda_low<=1;st<=14;end
    14:begin scl_low<=1;tx<=8'h6d;byte_index<=2;bitno<=7;st<=3;end
    20:begin sda_low<=0;st<=21;end
    21:begin scl_low<=0;st<=22;end
    22:if(scl_sync)begin result<={result[14:0],sda_sync};st<=23;end
    23:begin scl_low<=1;if(bitno==0)st<=24;else begin bitno<=bitno-1'b1;st<=20;end end
    24:begin sda_low<=!second_byte;st<=25;end
    25:begin scl_low<=0;st<=26;end
    26:if(scl_sync)st<=27;
    27:begin
     scl_low<=1;
     if(second_byte)begin
      if(reading_soc)begin soc<=result;valid<=1;end else vcell<=result;
      st<=30;
     end else begin second_byte<=1;bitno<=7;st<=20;end
    end
    30:begin sda_low<=1;scl_low<=1;st<=31;end
    31:begin scl_low<=0;st<=32;end
    32:if(scl_sync)begin sda_low<=0;st<=33;end
    33:begin
     if(!ack_bad&&!reading_soc)begin reading_soc<=1;st<=1;timer<=0;end
     else begin reading_soc<=0;st<=0;end
    end
    default:st<=0;
   endcase
  end
endmodule
