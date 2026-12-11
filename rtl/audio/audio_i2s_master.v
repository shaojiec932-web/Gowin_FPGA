// All sequential logic uses MCLK. BCLK is an output, never a fabric clock.
// 256*Fs MCLK, 64*Fs BCLK, 32-bit slots; I2S one-bit delay, 24-bit ADC.
module audio_i2s_master #(
 parameter integer STARTUP_FRAMES=1024,
 // PCM1808 clock-halt reset needs >=4 us (not seconds). Board wrappers
 // use a 10 ms halt, then >=8960/Fs + 1024/SCKI data-valid warm-up.
 // Simulation wrappers may shorten both waits explicitly.
 parameter integer ADC_HALT_CYCLES=0
)(
 input clk,rst_n,input sdin,output mclk,output reg bclk,lrck,sdout,
 output adc_gate_en,output dac_unmute,
 output reg rx_valid,output reg [31:0] rx_stereo,
 input tx_empty,input [31:0] tx_stereo,output reg tx_pop,
 output reg [31:0] underruns
);
 reg [1:0] div;reg [5:0] slot;reg [15:0] warmup;
 reg [31:0] adc_halt_count;
 reg [23:0] rxshift,left24;reg [31:0] txhold;
 wire rise=(div==1);wire fall=(div==3);
 assign mclk=clk;
 reg gate_enable;
 always @(negedge clk or negedge rst_n)
  if(!rst_n) begin gate_enable<=0;adc_halt_count<=0;end
  else if(!gate_enable) begin
   if(ADC_HALT_CYCLES<=1) begin gate_enable<=1;adc_halt_count<=0;end
   else if(adc_halt_count>=ADC_HALT_CYCLES-1) begin gate_enable<=1;adc_halt_count<=adc_halt_count;end
   else adc_halt_count<=adc_halt_count+1'b1;
  end
 assign adc_gate_en=gate_enable;
 assign dac_unmute=(warmup>=STARTUP_FRAMES);
 always @(posedge clk or negedge rst_n)
  if(!rst_n) begin
   div<=0;slot<=0;bclk<=0;lrck<=0;sdout<=0;warmup<=0;
   rxshift<=0;left24<=0;rx_stereo<=0;rx_valid<=0;
   txhold<=0;tx_pop<=0;underruns<=0;
  end else begin
   rx_valid<=0;tx_pop<=0;
   // Keep the complete ADC interface quiet during clock-halt reset. Restart
   // BCK/LRCK from a known left-slot boundary after the gate opens.
   if(!gate_enable) begin
    div<=0;slot<=0;bclk<=0;lrck<=0;sdout<=0;warmup<=0;
    rxshift<=0;left24<=0;rx_stereo<=0;txhold<=0;
   end else begin
   div<=div+1'b1;
   if(rise) begin
    bclk<=1;
    if(slot>=1&&slot<=24) rxshift<={rxshift[22:0],sdin};
    if(slot==24) begin
     if(!lrck) left24<={rxshift[22:0],sdin};
     else if(dac_unmute) begin
      rx_stereo<={left24[23:8],rxshift[22:7]};rx_valid<=1;
     end
    end
   end
   if(fall) begin
    bclk<=0;
    if(slot==31) begin
     slot<=0;lrck<=~lrck;sdout<=0;
     if(lrck) begin
      // Count valid startup frames only after SCKI has been released. This
      // covers PCM1808's 1024-SCKI plus 8960/Fs data-valid delay.
      if(gate_enable && warmup<STARTUP_FRAMES) warmup<=warmup+1'b1;
      if(!tx_empty) begin txhold<=tx_stereo;tx_pop<=1;end
      else begin txhold<=0;if(dac_unmute) underruns<=underruns+1'b1;end
     end
    end else begin
     slot<=slot+1'b1;
     // Next rising edge samples next bit; slot 0 is the I2S delay bit.
     if(slot<16) sdout<=lrck?txhold[15-slot]:txhold[31-slot];
     else sdout<=0;
    end
   end
   end
  end
endmodule
