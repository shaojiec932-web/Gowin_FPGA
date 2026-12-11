// IOLOGIC DDR serializer, not a shift register in general fabric.
module tmds_serializer_gowin(input pixel_clk,serial_clk,rst_n,
 input [9:0] symbol,output p,n);
 wire bit_out;
 OSER10 #(.GSREN("false"),.LSREN("true")) serializer(
  .PCLK(pixel_clk),.FCLK(serial_clk),.RESET(~rst_n),
  .D0(symbol[0]),.D1(symbol[1]),.D2(symbol[2]),.D3(symbol[3]),.D4(symbol[4]),
  .D5(symbol[5]),.D6(symbol[6]),.D7(symbol[7]),.D8(symbol[8]),.D9(symbol[9]),.Q(bit_out));
 TLVDS_OBUF differential_output(.I(bit_out),.O(p),.OB(n));
endmodule
