// Observation only: never gates or resets the audio path.
module board_audio_health #(parameter integer CLK_HZ=50000000)(
 input clk,rst_n,raw_valid,input [31:0] raw_pcm,input processed_valid,
 input adc_overflow_async,fir_overflow,output_full,dac_underflow_async,
 output [127:0] status
);
 (* ASYNC_REG="TRUE" *) reg [1:0] faults_s1,faults_s2;
 reg [31:0] window_timer,second_timer,received,processed;
 reg [15:0] seconds,errors,left_work,right_work,left_peak,right_peak;
 wire [15:0] abs_l=raw_pcm[31]?(~raw_pcm[31:16]+16'd1):raw_pcm[31:16];
 wire [15:0] abs_r=raw_pcm[15]?(~raw_pcm[15:0]+16'd1):raw_pcm[15:0];
 wire [15:0] left_next=raw_valid&&abs_l>left_work?abs_l:left_work;
 wire [15:0] right_next=raw_valid&&abs_r>right_work?abs_r:right_work;
 assign status={left_peak,right_peak,received,processed,errors,seconds};
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin
   faults_s1<=0;faults_s2<=0;window_timer<=0;second_timer<=0;
   received<=0;processed<=0;seconds<=0;errors<=0;
   left_work<=0;right_work<=0;left_peak<=0;right_peak<=0;
  end else begin
   faults_s1<={dac_underflow_async,adc_overflow_async};faults_s2<=faults_s1;
   errors<=errors|{12'd0,faults_s2[1],output_full,fir_overflow,faults_s2[0]};
   if(raw_valid)received<=received+1'b1;
   if(processed_valid)processed<=processed+1'b1;
   if(second_timer>=CLK_HZ-1)begin second_timer<=0;seconds<=seconds+1'b1;end
   else second_timer<=second_timer+1'b1;
   if(window_timer>=(CLK_HZ/5)-1)begin
    window_timer<=0;left_peak<=left_next;right_peak<=right_next;left_work<=0;right_work<=0;
   end else begin window_timer<=window_timer+1'b1;left_work<=left_next;right_work<=right_next;end
  end
endmodule
