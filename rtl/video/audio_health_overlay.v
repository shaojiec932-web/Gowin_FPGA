// Compact left/right peak readout. Internal counters stay off the instrument face.
module audio_health_overlay(input [10:0] x,input [9:0] y,input de,input [127:0] status,
 input clk,rst_n,output cover,output [23:0] rgb);
 reg [7:0] font[0:1023];
 initial $readmemh("data/font8x8.hex",font);
 localparam [111:0] LABEL="L 0000  R 0000";
 wire enabled=de&&x>=32&&x<256&&y>=96&&y<112;
 wire [3:0] column=(x-11'd32)>>4;
 reg [7:0] character;reg [3:0] nibble;
 always @*begin
  character=column<14?LABEL>>((13-column)*8):8'd32;
  if(column>=2&&column<=5)begin
   nibble=status[127:112]>>((5-column)*4);
   character=8'd48+nibble;
  end else if(column>=10&&column<=13)begin
   nibble=status[111:96]>>((13-column)*4);
   character=8'd48+nibble;
  end
 end
 reg [9:0] address1;reg [2:0] bit1,bit2,bit3;
 reg [7:0] glyph2,glyph3;reg [2:0] visible;
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin address1<=0;bit1<=0;bit2<=0;bit3<=0;glyph2<=0;glyph3<=0;visible<=0;end
  else begin
   address1<={character[6:0],y[3:1]};
   bit1<=x[3:1];visible<={visible[1:0],enabled};
   glyph2<=font[address1];bit2<=bit1;glyph3<=glyph2;bit3<=bit2;
  end
 assign cover=visible[2];
 assign rgb=glyph3[7-bit3]?24'hf5bc59:24'h202c27;
endmodule
