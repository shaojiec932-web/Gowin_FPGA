// Radix-2 DIT FFT, Hann window, 1/2 scaling at every stage (FFT / 1024).
// Ping-pong capture; outputs bins 0..512 in natural order, power=re^2+im^2.
// Sequential RAM access and one butterfly at a time. No licensed FFT IP needed.
module fft1024(input clk,rst_n,in_valid,input signed [15:0] sample,
 output reg bin_valid,output reg [9:0] bin_index,output reg [31:0] bin_power,
 output reg [31:0] frame_seq,output reg [31:0] dropped_frames,
 input [63:0] sample_index,input [31:0] config_seq,
 output reg [63:0] frame_sample,output reg [31:0] frame_config);
 // One synchronous read and one explicitly muxed write per bank. Separate
 // procedural accesses at different addresses would infer multiple ports
 // and force these arrays into flip-flops in Gowin synthesis.
 reg [31:0] ram0[0:1023],ram1[0:1023];
 reg [31:0] ram0_q,ram1_q;
 reg [15:0] win[0:1023];reg signed [17:0] cosrom[0:511],sinrom[0:511];
 initial begin
  $readmemh("data/hann1024.hex",win);
  $readmemh("data/twiddle_cos.hex",cosrom);$readmemh("data/twiddle_sin.hex",sinrom);
 end
 function [9:0] reverse10;input [9:0] x;integer i;
  begin for(i=0;i<10;i=i+1)reverse10[i]=x[9-i];end
 endfunction
 reg capture_bank,process_bank,busy;reg [9:0] count;
 reg [3:0] state,stage;reg [10:0] group_base;reg [9:0] j;
 reg signed [15:0] ar,ai;
 reg signed [17:0] cos_q,sin_q;
 reg [15:0] win_q;
 reg signed [15:0] capture_sample;
 reg [9:0] capture_addr;
 reg capture_pending,capture_write_bank;
 reg signed [33:0] p1,p2,p3,p4;
 reg signed [15:0] yr0,yi0,yr1,yi1;
 wire [10:0] half_size=11'd1<<stage;
 wire [9:0] addr_a=group_base+j;
 wire [9:0] addr_b=group_base+j+half_size;
 wire [8:0] tw=j<<(9-stage);
 wire signed [32:0] windowed=$signed(capture_sample)*$signed({1'b0,win_q});
 wire signed [32:0] window_scaled=windowed>>>15;
 wire signed [34:0] tr=($signed(p1)-$signed(p2))>>>16;
 wire signed [34:0] ti=($signed(p3)+$signed(p4))>>>16;
 reg [9:0] out_index;
 wire [31:0] process_data=process_bank?ram1_q:ram0_q;
 wire signed [15:0] ore=process_data[31:16],oim=process_data[15:0];
 reg [63:0] cap_sample;reg [31:0] cap_config;reg cap_changed;
 wire [31:0] ore2=$signed(ore)*$signed(ore);
 wire [31:0] oim2=$signed(oim)*$signed(oim);
 wire [9:0] read_addr=state==1?addr_a:(state==2?addr_b:out_index);
 wire butterfly_write=busy&&(state==5||state==6);
 wire [9:0] butterfly_addr=state==5?addr_a:addr_b;
 wire [31:0] butterfly_data=state==5?{yr0,yi0}:{yr1,yi1};
 wire write0_capture=capture_pending&&!capture_write_bank;
 wire write1_capture=capture_pending&&capture_write_bank;
 wire [9:0] write0_addr=write0_capture?capture_addr:butterfly_addr;
 wire [9:0] write1_addr=write1_capture?capture_addr:butterfly_addr;
 wire [31:0] captured_data={window_scaled[15:0],16'd0};
 wire [31:0] write0_data=write0_capture?captured_data:butterfly_data;
 wire [31:0] write1_data=write1_capture?captured_data:butterfly_data;
 always @(posedge clk)begin
  win_q<=win[count];cos_q<=cosrom[tw];sin_q<=sinrom[tw];
  capture_sample<=sample;capture_addr<=reverse10(count);capture_write_bank<=capture_bank;
  ram0_q<=ram0[read_addr];ram1_q<=ram1[read_addr];
  if(rst_n&&(write0_capture||(butterfly_write&&!process_bank)))ram0[write0_addr]<=write0_data;
  if(rst_n&&(write1_capture||(butterfly_write&&process_bank)))ram1[write1_addr]<=write1_data;
 end
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)capture_pending<=0;
  else capture_pending<=in_valid;
 end
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin
   capture_bank<=0;process_bank<=1;busy<=0;count<=0;state<=0;stage<=0;group_base<=0;j<=0;
   bin_valid<=0;bin_index<=0;bin_power<=0;frame_seq<=0;dropped_frames<=0;out_index<=0;
   p1<=0;p2<=0;p3<=0;p4<=0;yr0<=0;yi0<=0;yr1<=0;yi1<=0;
   cap_sample<=0;cap_config<=0;cap_changed<=0;frame_sample<=0;frame_config<=0;
  end else begin
   bin_valid<=0;
   if(in_valid)begin
    if(count==0)begin cap_sample<=sample_index;cap_config<=config_seq;cap_changed<=0;end
    else if(config_seq!=cap_config)cap_changed<=1;
    count<=count+1'b1;
    if(count==1023)begin
     if(!busy&&!cap_changed&&config_seq==cap_config)begin process_bank<=capture_bank;capture_bank<=~capture_bank;
      frame_sample<=cap_sample;frame_config<=cap_config;
      busy<=1;state<=1;stage<=0;group_base<=0;j<=0;end
     else dropped_frames<=dropped_frames+1'b1;
    end
   end
   if(busy)case(state)
    1:state<=2;
    2:begin ar<=ore;ai<=oim;state<=3;end
    3:begin p1<=ore*cos_q;p2<=oim*sin_q;p3<=ore*sin_q;p4<=oim*cos_q;state<=4;end
    4:begin yr0<=($signed(ar)+tr)>>>1;yi0<=($signed(ai)+ti)>>>1;
      yr1<=($signed(ar)-tr)>>>1;yi1<=($signed(ai)-ti)>>>1;state<=5;end
    5:state<=6;
    6:begin
     state<=1;
     if(j+11'd1==half_size)begin
      j<=0;
      if(group_base+(half_size<<1)>=1024)begin
       group_base<=0;
       if(stage==9)begin state<=8;out_index<=0;end else stage<=stage+1'b1;
      end else group_base<=group_base+(half_size<<1);
     end else j<=j+1'b1;
    end
    8:state<=9;
    9:begin bin_valid<=1;bin_index<=out_index;bin_power<=ore2+oim2;
     if(out_index==512)begin busy<=0;state<=0;frame_seq<=frame_seq+1'b1;end
     else begin out_index<=out_index+1'b1;state<=8;end
    end
   endcase
  end
endmodule
