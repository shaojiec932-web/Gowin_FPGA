// Dual-clock FIFO. DEPTH must be 2**ADDR_BITS; resets assert together.
module async_fifo #(parameter WIDTH=32, ADDR_BITS=4)(
 input wr_clk,wr_rst_n,wr_en,input [WIDTH-1:0] wr_data,output full,
 input rd_clk,rd_rst_n,rd_en,output [WIDTH-1:0] rd_data,output empty
);
 reg [WIDTH-1:0] mem[0:(1<<ADDR_BITS)-1];
 reg [ADDR_BITS:0] wb, wg, rb, rg;
 (* ASYNC_REG="TRUE" *) reg [ADDR_BITS:0] rg1,rg2,wg1,wg2;
 wire [ADDR_BITS:0] wn=wb+1'b1;
 wire [ADDR_BITS:0] wgn=(wn>>1)^wn;
 // Current-pointer comparison: a slot becomes full only after its write.
 assign full=(wg=={~rg2[ADDR_BITS:ADDR_BITS-1],rg2[ADDR_BITS-2:0]});
 assign empty=(rg==wg2);
 assign rd_data=mem[rb[ADDR_BITS-1:0]];
 always @(posedge wr_clk or negedge wr_rst_n)
  if(!wr_rst_n) begin wb<=0;wg<=0;rg1<=0;rg2<=0;end
  else begin
   rg1<=rg;rg2<=rg1;
   if(wr_en&&!full) begin mem[wb[ADDR_BITS-1:0]]<=wr_data;wb<=wn;wg<=wgn;end
  end
 always @(posedge rd_clk or negedge rd_rst_n)
  if(!rd_rst_n) begin rb<=0;rg<=0;wg1<=0;wg2<=0;end
  else begin
   wg1<=wg;wg2<=wg1;
   if(rd_en&&!empty) begin rb<=rb+1'b1;rg<=((rb+1'b1)>>1)^(rb+1'b1);end
  end
endmodule
