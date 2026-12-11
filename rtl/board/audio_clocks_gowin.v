// Board has no audio oscillator. 50/4=12.5 MHz, Fs=12.5MHz/256.
// This is 48828.125 Hz, deliberately not labelled as 48 kHz.
module audio_clocks_gowin(input clk,rst_n,output mclk,locked);
 video_pll_gowin #(.FIN("50"),.IDIV(3),.FBDIV(0),.ODIV(64)) pll(
  clk,rst_n,mclk,locked);
endmodule
