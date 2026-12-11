// Time-multiplexed 64-tap Q1.15 FIR, one MAC per clock.
// ROM layout: bank0 low-pass, bank1 high-pass, bank2 band-pass.
module fir64 #(parameter OUTPUT_PIPELINE=0)(input clk,rst_n,input in_valid,input signed [15:0] in_data,
 input [1:0] preset,input bypass,input [2:0] attenuation,input mute,
 output ready,output reg out_valid,output reg signed [15:0] out_data,
 output reg clip,output reg [31:0] overruns);
 reg signed [15:0] coeff[0:191];reg signed [15:0] hist[0:63];
 reg [5:0] wrptr,base,tap;reg [1:0] bank;reg busy;
 reg bp,mt;reg [2:0] att;reg signed [15:0] raw;
 reg signed [47:0] acc;reg signed [31:0] product;
 reg signed [47:0] final_total;reg finishing;
 reg signed [47:0] total,scaled;
 integer i;
 initial $readmemh("data/fir64.hex",coeff);
 assign ready=!busy;
 always @* begin
  product=hist[(base-tap)&6'h3f]*coeff[bank*64+tap];
  total=acc+{{16{product[31]}},product};
  if(bp)scaled=$signed(raw);else scaled=(OUTPUT_PIPELINE?final_total:total)>>>15;
  scaled=scaled>>>att;
 end
 always @(posedge clk or negedge rst_n)
  if(!rst_n) begin
   wrptr<=0;base<=0;tap<=0;bank<=0;busy<=0;acc<=0;bp<=1;mt<=0;att<=0;raw<=0;
   out_valid<=0;out_data<=0;clip<=0;overruns<=0;final_total<=0;finishing<=0;
   for(i=0;i<64;i=i+1)hist[i]<=0;
  end else begin
   out_valid<=0;clip<=0;
   if(in_valid&&!ready)overruns<=overruns+1'b1;
   if(in_valid&&ready) begin
    hist[wrptr]<=in_data;base<=wrptr;wrptr<=wrptr+1'b1;
    tap<=0;acc<=0;busy<=1;finishing<=0;raw<=in_data;bp<=bypass;att<=attenuation;mt<=mute;
    bank<=(preset>2)?0:preset;
   end else if(busy) begin
    if(OUTPUT_PIPELINE&&tap==63&&!finishing)begin
     // Separate the final MAC from attenuation/saturation for 50 MHz timing.
     // Default 0 preserves the old targets' cycle-by-cycle behavior.
     final_total<=total;finishing<=1;
    end else if(tap==63) begin
     busy<=0;finishing<=0;out_valid<=1;
     if(mt)out_data<=0;
     else if(scaled>32767)begin out_data<=32767;clip<=1;end
     else if(scaled< -32768)begin out_data<=-32768;clip<=1;end
     else out_data<=scaled[15:0];
    end else begin acc<=total;tap<=tap+1'b1;end
   end
  end
endmodule
