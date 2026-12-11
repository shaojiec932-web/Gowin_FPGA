// Socket 0 UDP, static addressing. 8 KiB TX/RX, other sockets disabled.
// Register access is FDM1; TX/RX pointers wrap modulo 65536 (buffer modulo 8192).
module w5500_udp #(
 parameter CLK_HZ=27000000,SPI_HALF_DIV=1,RESET_CYCLES=27000,BOOT_CYCLES=1620000,
 parameter EXTERNAL_RESET_ACK=0,TX_READ_LATENCY=0,
 parameter [47:0] MAC=48'h02_47_31_00_00_01,
 parameter [31:0] IP=32'hc0a80ae6,GATEWAY=32'hc0a80a01,MASK=32'hffffff00,HOST_IP=32'hc0a80a02,
 parameter [15:0] LOCAL_PORT=5000,HOST_PORT=5001
)(input clk,rst_n,input miso,output sck,mosi,cs_n,output reg reset_n,
 input tx_valid,input [15:0] tx_length,output reg [10:0] tx_addr,input [7:0] tx_data,
 output reg tx_done,output reg initialized,link_up,
 output reg rx_valid,rx_last,rx_begin,output reg [7:0] rx_data,
 output reg [31:0] packets_sent,send_errors,packets_received,
 output reg [7:0] error_code,input external_reset_n_i);
 reg start,write_en;reg [15:0] address;reg [4:0] block;reg [7:0] wdata;
 wire [7:0] rdata;wire spi_busy,done;
 w5500_reg_spi #(.HALF_DIV(SPI_HALF_DIV)) spi(clk,rst_n,start,address,block,write_en,wdata,miso,rdata,spi_busy,done,sck,mosi,cs_n);
 reg [7:0] st,ret;reg [31:0] delay_count,watchdog;
 reg [5:0] init_index;reg [28:0] init_word;
 reg [15:0] pointer,rx_pointer,space,count,length,rx_length,rx_total,snapshot,previous;
 reg [7:0] highbyte;reg [3:0] header_index;reg [7:0] payload_header[0:7];
 reg [15:0] poll_counter;reg poll_due;
 // W5500 public register table; common block=0, socket0=1.
 function [28:0] init_entry;input [5:0] n;reg [4:0] b;reg [15:0] a;reg [7:0] d;integer q;
  begin b=0;a=0;d=0;
   if(n<4)begin a=1+n;d=GATEWAY>>(8*(3-n));end
   else if(n<8)begin a=5+n-4;d=MASK>>(8*(7-n));end
   else if(n<14)begin a=9+n-8;d=MAC>>(8*(13-n));end
   else if(n<18)begin a=15+n-14;d=IP>>(8*(17-n));end
   else case(n)
    18:begin a=16'h19;d=8'h07;end
    19:begin a=16'h1a;d=8'hd0;end
    20:begin a=16'h1b;d=3;end
    35:begin b=1;a=16'h1e;d=8;end
    36:begin b=1;a=16'h1f;d=8;end
    37:begin b=1;a=0;d=2;end
    38:begin b=1;a=4;d=LOCAL_PORT[15:8];end
    39:begin b=1;a=5;d=LOCAL_PORT[7:0];end
    40,41,42,43:begin b=1;a=12+n-40;d=HOST_IP>>(8*(43-n));end
    44:begin b=1;a=16;d=HOST_PORT[15:8];end
    45:begin b=1;a=17;d=HOST_PORT[7:0];end
    default:begin q=n-21;b=1+4*(1+q/2);a=16'h1e+(q%2);d=0;end
   endcase
   init_entry={b,a,d};
  end
 endfunction
 task access_reg;input [4:0] b;input [15:0] a;input w;input [7:0] d;input [7:0] next_st;
  begin block<=b;address<=a;write_en<=w;wdata<=d;start<=1;ret<=next_st;st<=250;end
 endtask
 always @* init_word=init_entry(init_index);
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin
   st<=0;ret<=0;delay_count<=0;watchdog<=0;start<=0;address<=0;block<=0;write_en<=0;wdata<=0;
   reset_n<=0;initialized<=0;link_up<=0;tx_done<=0;tx_addr<=0;
   rx_valid<=0;rx_last<=0;rx_begin<=0;rx_data<=0;
   packets_sent<=0;send_errors<=0;packets_received<=0;error_code<=0;
   pointer<=0;rx_pointer<=0;space<=0;count<=0;length<=0;rx_length<=0;rx_total<=0;
   snapshot<=0;previous<=16'hffff;highbyte<=0;header_index<=0;init_index<=0;poll_counter<=0;poll_due<=1;
  end else begin
   start<=0;tx_done<=0;rx_valid<=0;rx_last<=0;rx_begin<=0;
   poll_counter<=poll_counter+1'b1;if(poll_counter==0)poll_due<=1;
   if(st!=0&&st!=1&&st!=10)watchdog<=watchdog+1'b1;else watchdog<=0;
   if(watchdog>CLK_HZ*2)begin
    st<=0;reset_n<=0;initialized<=0;link_up<=0;delay_count<=0;watchdog<=0;
    error_code<=8'h80;send_errors<=send_errors+1'b1;
    if(tx_valid)tx_done<=1;
   end else case(st)
    0:if(EXTERNAL_RESET_ACK&&external_reset_n_i)delay_count<=0;
      else if(delay_count>=RESET_CYCLES)begin reset_n<=1;delay_count<=0;st<=1;end else delay_count<=delay_count+1'b1;
    1:if(EXTERNAL_RESET_ACK&&!external_reset_n_i)delay_count<=0;
      else if(delay_count>=BOOT_CYCLES)begin delay_count<=0;access_reg(0,16'h39,0,0,2);end else delay_count<=delay_count+1'b1;
    2:if(rdata==4)begin init_index<=0;st<=3;end else begin error_code<=1;st<=0;reset_n<=0;end
    3:access_reg(init_word[28:24],init_word[23:8],1,init_word[7:0],4);
    4:if(init_index==45)access_reg(1,1,1,8'h01,5);else begin init_index<=init_index+1'b1;st<=3;end
    5:access_reg(1,1,0,0,6);
    6:if(rdata==0)access_reg(1,3,0,0,7);else st<=5;
    7:if(rdata==8'h22)begin initialized<=1;error_code<=0;st<=8;end else st<=5;
    8:access_reg(0,16'h2e,0,0,9);
    9:begin link_up<=rdata[0];st<=10;end
    10:begin
     if(poll_due)begin poll_due<=0;previous<=16'hffff;st<=50;end
     else if(tx_valid&&link_up)begin length<=tx_length;count<=0;tx_addr<=0;previous<=16'hffff;st<=20;end
    end
    // Stable 16-bit TX free-space read, then read hardware write pointer.
    20:access_reg(1,16'h20,0,0,21);
    21:begin highbyte<=rdata;access_reg(1,16'h21,0,0,22);end
    22:if({highbyte,rdata}!=previous)begin previous<={highbyte,rdata};st<=20;end
       else if({highbyte,rdata}<length||length==0||length>2048)st<=44;
       else access_reg(1,16'h24,0,0,23);
    23:begin highbyte<=rdata;access_reg(1,16'h25,0,0,24);end
    24:begin pointer<={highbyte,rdata};st<=25;end
    25:if(TX_READ_LATENCY!=0)st<=65;else access_reg(2,pointer&16'h1fff,1,tx_data,26);
    65:access_reg(2,pointer&16'h1fff,1,tx_data,26);
    26:begin pointer<=pointer+1'b1;count<=count+1'b1;tx_addr<=tx_addr+1'b1;
       if(count+1==length)st<=27;else st<=25;end
    27:access_reg(1,16'h24,1,pointer[15:8],28);
    28:access_reg(1,16'h25,1,pointer[7:0],29);
    29:access_reg(1,2,1,8'h18,30);
    30:access_reg(1,1,1,8'h20,31);
    31:access_reg(1,1,0,0,32);
    32:if(rdata==0)st<=33;else st<=31;
    33:access_reg(1,2,0,0,34);
    34:if(rdata[3])begin error_code<=3;st<=44;end
       else if(rdata[4])begin packets_sent<=packets_sent+1'b1;tx_done<=1;st<=8;end
       else st<=33;
    44:begin send_errors<=send_errors+1'b1;tx_done<=1;st<=8;end
    // RX header: source IP(4), source port(2), payload length(2).
    50:access_reg(1,16'h26,0,0,51);
    51:begin highbyte<=rdata;access_reg(1,16'h27,0,0,52);end
    52:if({highbyte,rdata}!=previous)begin previous<={highbyte,rdata};st<=50;end
       else if({highbyte,rdata}<8)st<=8;
       else begin rx_total<={highbyte,rdata};access_reg(1,16'h28,0,0,53);end
    53:begin highbyte<=rdata;access_reg(1,16'h29,0,0,54);end
    54:begin rx_pointer<={highbyte,rdata};header_index<=0;st<=55;end
    55:access_reg(3,rx_pointer&16'h1fff,0,0,56);
    56:begin
     payload_header[header_index]<=rdata;rx_pointer<=rx_pointer+1'b1;
     if(header_index==7)begin rx_length<={payload_header[6],rdata};count<=0;st<=57;end
     else begin header_index<=header_index+1'b1;st<=55;end
    end
    57:if(rx_length==0)st<=60;
       else if(rx_length>2048||rx_length+17'd8>rx_total)begin
        // Discard all occupied bytes on impossible header; recover socket ring.
        rx_pointer<=rx_pointer-16'd8+rx_total;error_code<=4;st<=60;
       end else begin rx_begin<=1;st<=58;end
    58:access_reg(3,rx_pointer&16'h1fff,0,0,59);
    59:begin
     rx_data<=rdata;rx_valid<=1;rx_last<=(count+1==rx_length);
     rx_pointer<=rx_pointer+1'b1;count<=count+1'b1;
     if(count+1==rx_length)st<=60;else st<=58;
    end
    60:access_reg(1,16'h28,1,rx_pointer[15:8],61);
    61:access_reg(1,16'h29,1,rx_pointer[7:0],62);
    62:access_reg(1,1,1,8'h40,63);
    63:access_reg(1,1,0,0,64);
    64:if(rdata==0)begin packets_received<=packets_received+1'b1;st<=8;end else st<=63;
    250:if(done)st<=ret;
    default:st<=0;
   endcase
  end
endmodule
