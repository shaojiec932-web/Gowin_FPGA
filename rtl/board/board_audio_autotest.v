// Temporary isolation test: 8s internal tone -> 8s Line -> 8s Mic, repeat.
// 390625 samples at Fs=48828.125Hz is exactly 8 seconds. Physical keys
// cannot prevent this sequence. Tone amplitude is limited to 5000 counts.
module board_audio_autotest #(parameter PHASE_SAMPLES=390625)(
 input clk,rst_n,sample_tick,
 output reg [1:0] stage,output mic,tone,
 output signed [15:0] tone_sample,output reg [31:0] config_seq);
 reg [18:0] count;reg [23:0] phase;
 reg signed [15:0] sine[0:31];
 initial $readmemh("data/tone32.hex",sine);
 assign tone=stage==0;
 assign mic=stage==2;
 // DDS: 343597/2^24 * 48828.125 = approximately 999.999Hz.
 assign tone_sample=$signed(sine[phase[23:19]])>>>2;
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin count<=0;stage<=0;phase<=0;config_seq<=0;end
  else if(sample_tick)begin
   phase<=phase+24'd343597;
   if(count==PHASE_SAMPLES-1)begin
    count<=0;stage<=stage==2?0:stage+1'b1;config_seq<=config_seq+1'b1;
   end else count<=count+1'b1;
  end
endmodule
