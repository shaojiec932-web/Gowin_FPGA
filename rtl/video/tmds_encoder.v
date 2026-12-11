// DVI video/control coding. Bit 0 is transmitted first. One pixel latency.
module tmds_encoder(input clk,rst_n,input [7:0] data,
 input de,input [1:0] control,output reg [9:0] symbol);
 reg [8:0] qm;reg [9:0] next_symbol;
 reg signed [5:0] disparity,next_disparity;
 integer n,k,ones,balance;reg use_xnor;
 always @* begin
  n=0;for(k=0;k<8;k=k+1)n=n+data[k];
  use_xnor=(n>4)||((n==4)&&!data[0]);
  qm[0]=data[0];
  for(k=1;k<8;k=k+1)qm[k]=use_xnor?~(qm[k-1]^data[k]):qm[k-1]^data[k];
  qm[8]=!use_xnor;
  ones=0;for(k=0;k<8;k=k+1)ones=ones+qm[k];
  balance=2*ones-8;
  next_disparity=disparity;next_symbol=0;
  if(!de)begin
   next_disparity=0;
   case(control)
    0:next_symbol=10'b1101010100;1:next_symbol=10'b0010101011;
    2:next_symbol=10'b0101010100;3:next_symbol=10'b1010101011;
   endcase
  end else if(disparity==0||balance==0)begin
   next_symbol={~qm[8],qm[8],qm[8]?qm[7:0]:~qm[7:0]};
   next_disparity=disparity+(qm[8]?balance:-balance);
  end else if((disparity>0&&balance>0)||(disparity<0&&balance<0))begin
   next_symbol={1'b1,qm[8],~qm[7:0]};
   next_disparity=disparity-balance+(qm[8]?2:0);
  end else begin
   next_symbol={1'b0,qm[8],qm[7:0]};
   next_disparity=disparity+balance-(qm[8]?0:2);
  end
 end
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin symbol<=10'b1101010100;disparity<=0;end
  else begin symbol<=next_symbol;disparity<=next_disparity;end
endmodule
