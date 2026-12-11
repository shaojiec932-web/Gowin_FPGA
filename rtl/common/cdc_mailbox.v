// Bundled data mailbox: source holds the bus until destination acknowledges.
module cdc_mailbox #(parameter WIDTH=32)(
 input src_clk,src_rst_n,src_send,input [WIDTH-1:0] src_data,output src_busy,
 input dst_clk,dst_rst_n,output reg dst_valid,output reg [WIDTH-1:0] dst_data
);
 reg req,ack;reg [WIDTH-1:0] hold_data;
 (* ASYNC_REG="TRUE" *) reg a1,a2,r1,r2;
 assign src_busy=req!=a2;
 always @(posedge src_clk or negedge src_rst_n)
  if(!src_rst_n) begin req<=0;hold_data<=0;a1<=0;a2<=0;end
  else begin a1<=ack;a2<=a1;if(src_send&&!src_busy) begin hold_data<=src_data;req<=~req;end end
 always @(posedge dst_clk or negedge dst_rst_n)
  if(!dst_rst_n) begin r1<=0;r2<=0;ack<=0;dst_data<=0;dst_valid<=0;end
  else begin
   r1<=req;r2<=r1;dst_valid<=0;
   if(r2!=ack) begin dst_data<=hold_data;dst_valid<=1;ack<=r2;end
  end
endmodule
