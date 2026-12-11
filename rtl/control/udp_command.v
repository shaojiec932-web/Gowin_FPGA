// 18-byte command: G1C1, seq BE32, address, 3 zero bytes, value BE32, CRC16 BE.
module udp_command(input clk,rst_n,packet_begin,byte_valid,last,input [7:0] data,
 output reg write_valid,output reg [7:0] address,output reg [31:0] value,seq,
 output reg [31:0] bad_packets);
 reg [15:0] crc,received_crc;reg [31:0] magic,seqhold,valhold;reg [23:0] reserved;
 reg [15:0] n;reg [7:0] addrhold;
 function [15:0] step;input [15:0] c;input [7:0] d;reg [15:0] t;integer i;
  begin t=c^{d,8'h00};for(i=0;i<8;i=i+1)t=t[15]?(t<<1)^16'h1021:t<<1;step=t;end
 endfunction
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin crc<=16'hffff;received_crc<=0;magic<=0;seqhold<=0;valhold<=0;reserved<=0;
   n<=0;addrhold<=0;write_valid<=0;address<=0;value<=0;seq<=0;bad_packets<=0;end
  else begin
   write_valid<=0;
   if(packet_begin)begin n<=0;crc<=16'hffff;magic<=0;seqhold<=0;valhold<=0;reserved<=0;end
   if(byte_valid)begin
    if(n!=65535)n<=n+1'b1;
    if(n<16)crc<=step(crc,data);
    if(n<4)magic<={magic[23:0],data};
    else if(n<8)seqhold<={seqhold[23:0],data};
    else if(n==8)addrhold<=data;
    else if(n<12)reserved<={reserved[15:0],data};
    else if(n<16)valhold<={valhold[23:0],data};
    else if(n==16)received_crc[15:8]<=data;
    if(last)begin
     if(n==17&&magic==32'h47314331&&reserved==0&&{received_crc[15:8],data}==crc)begin
      write_valid<=1;address<=addrhold;value<=valhold;seq<=seqhold;
     end else bad_packets<=bad_packets+1'b1;
    end
   end
  end
endmodule
