// W5500 FDM1: one data byte + 24-bit header, CS stays low for all 32 bits.
module w5500_reg_spi #(parameter HALF_DIV=2)(
 input clk,rst_n,start,input [15:0] address,input [4:0] block,
 input write_en,input [7:0] write_data,input miso,
 output reg [7:0] read_data,output reg busy,done,
 output reg sck,mosi,cs_n
);
 reg [31:0] shift;reg [7:0] rx;reg [5:0] bitno;reg [15:0] div;
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin shift<=0;rx<=0;bitno<=0;div<=0;read_data<=0;busy<=0;done<=0;sck<=0;mosi<=0;cs_n<=1;end
  else begin
   done<=0;
   if(!busy)begin
    if(start)begin
     shift<={address,block,write_en,2'b01,write_data};
     mosi<=address[15];cs_n<=0;busy<=1;div<=0;bitno<=0;rx<=0;sck<=0;
    end
   end else if(div==HALF_DIV-1)begin
    div<=0;
    if(!sck)begin sck<=1;rx<={rx[6:0],miso};end
    else begin
     sck<=0;
     if(bitno==31)begin busy<=0;done<=1;cs_n<=1;mosi<=0;read_data<=rx;end
     else begin bitno<=bitno+1'b1;shift<={shift[30:0],1'b0};mosi<=shift[30];end
    end
   end else div<=div+1'b1;
  end
endmodule
