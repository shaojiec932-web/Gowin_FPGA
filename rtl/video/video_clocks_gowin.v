// Real GW2A primitives; input MUST be 50 MHz. No fabric clock dividers.
// Modes 1/2: 50 -> 55 -> 371.25 MHz, CLKDIV /5 -> 74.25 MHz.
// Modes 1/3 are 1080p30/24; mode 2 is 720p60. Raster totals set refresh.
// Exact integer ratios; cascaded PLL routing/jitter must pass Gowin PnR.
// Mode 0: 50 -> 200 MHz, CLKDIV /5 -> 40 MHz (800x600p60.317).
module video_clocks_gowin #(parameter VIDEO_MODE=1)(input ref_clk,rst_n,
 output serial_clk,pixel_clk,locked);
 generate if(VIDEO_MODE!=0)begin:hd
  wire intermediate_clk,first_locked,second_ready,second_locked;
  // PFD = 5 MHz, VCO = 880 MHz, output = 55 MHz.
  video_pll_gowin #(.FIN("50"),.IDIV(9),.FBDIV(10),.ODIV(16)) reference(
   ref_clk,rst_n,intermediate_clk,first_locked);
  reset_sync stage_reset(intermediate_clk,rst_n&&first_locked,second_ready);
  // PFD = 13.75 MHz, VCO = 742.5 MHz, output = 371.25 MHz.
  video_pll_gowin #(.FIN("55"),.IDIV(3),.FBDIV(26),.ODIV(2)) serial(
   intermediate_clk,second_ready,serial_clk,second_locked);
  assign locked=first_locked&&second_locked;
 end else begin:svga
  video_pll_gowin #(.FIN("50"),.IDIV(0),.FBDIV(3),.ODIV(4)) serial(
   ref_clk,rst_n,serial_clk,locked);
 end endgenerate
 CLKDIV #(.DIV_MODE("5"),.GSREN("false")) divider(
  .HCLKIN(serial_clk),.RESETN(rst_n&&locked),.CALIB(1'b1),.CLKOUT(pixel_clk));
endmodule

module video_pll_gowin #(parameter FIN="50",IDIV=0,FBDIV=3,ODIV=4)(
 input ref_clk,rst_n,output out_clk,locked);
 rPLL #(.FCLKIN(FIN),.IDIV_SEL(IDIV),.FBDIV_SEL(FBDIV),.ODIV_SEL(ODIV),
  .DYN_IDIV_SEL("false"),.DYN_FBDIV_SEL("false"),.DYN_ODIV_SEL("false"),
  .CLKFB_SEL("internal"),.CLKOUT_BYPASS("false"),.CLKOUTP_BYPASS("false"),
  .CLKOUTD_BYPASS("false"),.DYN_DA_EN("true"),.PSDA_SEL("0000"),
  .DUTYDA_SEL("1000"),.CLKOUT_FT_DIR(1'b1),.CLKOUTP_FT_DIR(1'b1),
  .CLKOUT_DLY_STEP(0),.CLKOUTP_DLY_STEP(0),.DYN_SDIV_SEL(2),
  .CLKOUTD_SRC("CLKOUT"),.CLKOUTD3_SRC("CLKOUT"),.DEVICE("GW2A-18C")) pll(
  .CLKIN(ref_clk),.RESET(~rst_n),.RESET_P(1'b0),.CLKFB(1'b0),
  .FBDSEL(6'd0),.IDSEL(6'd0),.ODSEL(6'd0),.PSDA(4'd0),.DUTYDA(4'd0),.FDLY(4'd0),
  .CLKOUT(out_clk),.LOCK(locked),.CLKOUTP(),.CLKOUTD(),.CLKOUTD3());
endmodule
