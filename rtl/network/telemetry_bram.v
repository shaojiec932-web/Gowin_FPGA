// Same G1A1 wire format as telemetry.v, with synchronous, single-write-port
// memories that infer BSRAM. Consumer must allow a clock after tx_addr changes.
// PCM ping-pong banks and FFT snapshot never stall the audio pipeline.
module telemetry_bram #(parameter integer STATUS_WORDS=20)(input clk,rst_n,stream_enable,in_valid,input [15:0] raw,processed,
 input [63:0] sample_index,input [31:0] config_seq,
 input bin_valid,input [9:0] bin_index,input [31:0] bin_power,input [63:0] fft_stamp,input [31:0] fft_config,
 input [15:0] rms,peak,zcr,input event_active,input [31:0] event_count,net_errors,
 input [15:0] battery_soc,input [7:0] flags,input status_tick,input [STATUS_WORDS*32-1:0] status_words,
 output reg tx_valid,output reg [15:0] tx_length,input tx_done,
 input [10:0] tx_addr,output reg [7:0] tx_data,output reg [31:0] dropped_blocks);
 reg [7:0] packet[0:2047];reg [31:0] pcm[0:255],spectrum[0:255];
 reg [6:0] pcm_n;reg [1:0] pcm_ready;
 reg spec_ready,capture_bank,packet_bank,spec_collect,pcm_collect;
 reg [63:0] pcm_stamp[0:1];reg [31:0] pcm_config[0:1];
 reg [63:0] spec_stamp,stamp;reg [31:0] spec_config,cfg,sequence_number;
 reg [1:0] state;reg [10:0] n;reg spectrum_packet,status_packet,status_pending;
 reg [STATUS_WORDS*32-1:0] status_hold;
 reg [7:0] flags_hold;reg event_hold;reg [15:0] rms_hold,peak_hold,zcr_hold,soc_hold;
 reg [7:0] errors_hold,drops_hold;
 wire chosen_bank=pcm_ready[1]&&(!pcm_ready[0]||pcm_stamp[1]<pcm_stamp[0]);
 // Decide ownership at the first sample of a block. If a busy bank is
 // released halfway through a skipped block, wait for the next boundary;
 // otherwise its old timestamp would describe a mixture of old/new samples.
 wire pcm_accept=pcm_n==0?!pcm_ready[capture_bank]:pcm_collect;
 wire config_changed=pcm_n!=0&&pcm_accept&&pcm_config[capture_bank]!=config_seq;
 wire pcm_we=in_valid&&pcm_accept;
 wire [7:0] pcm_wa={capture_bank,config_changed?7'd0:pcm_n};
 wire spec_we=bin_valid&&!spec_ready&&(spec_collect||bin_index==0)&&!bin_index[0]&&bin_index<512;
 wire [10:0] offset=n-11'd32;
 reg [31:0] pcm_q,spec_q;
 // No memory reset. Valid/ready flags prevent reading unwritten contents.
 always @(posedge clk)begin
  if(pcm_we)pcm[pcm_wa]<={raw,processed};
  if(spec_we)spectrum[bin_index[8:1]]<=bin_power;
  pcm_q<=pcm[{packet_bank,offset[8:2]}];
  spec_q<=spectrum[offset[9:2]];
  tx_data<=packet[tx_addr];
 end
 reg [7:0] packet_byte;reg [31:0] word;
 always @*begin
  word=status_packet?(status_hold>>(offset[6:2]*32)):(spectrum_packet?spec_q:pcm_q);
  packet_byte=0;
  case(n)
   0:packet_byte=8'h47;1:packet_byte=8'h31;2:packet_byte=8'h41;3:packet_byte=8'h31;
   4:packet_byte=1;5:packet_byte=status_packet?3:(spectrum_packet?2:1);
   6:packet_byte=flags_hold;7:packet_byte={7'd0,event_hold};
   8,9,10,11:packet_byte=sequence_number>>(8*(11-n));
   12,13,14,15,16,17,18,19:packet_byte=stamp>>(8*(19-n));
   20,21,22,23:packet_byte=cfg>>(8*(23-n));
   24:packet_byte=rms_hold[15:8];25:packet_byte=rms_hold[7:0];
   26:packet_byte=peak_hold[15:8];27:packet_byte=peak_hold[7:0];
   28:packet_byte=zcr_hold[7:0];29:packet_byte=soc_hold[15:8];
   30:packet_byte=drops_hold;31:packet_byte=errors_hold;
   default:case(n[1:0])
    0:packet_byte=word[31:24];1:packet_byte=word[23:16];
    2:packet_byte=word[15:8];3:packet_byte=word[7:0];
   endcase
  endcase
 end
 always @(posedge clk)if(state==2)packet[n]<=packet_byte;
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin
   pcm_n<=0;pcm_ready<=0;spec_ready<=0;capture_bank<=0;packet_bank<=0;spec_collect<=0;pcm_collect<=0;
   pcm_stamp[0]<=0;pcm_stamp[1]<=0;pcm_config[0]<=0;pcm_config[1]<=0;
   spec_stamp<=0;spec_config<=0;stamp<=0;cfg<=0;sequence_number<=0;
   state<=0;n<=0;spectrum_packet<=0;status_packet<=0;status_pending<=0;status_hold<=0;
   flags_hold<=0;event_hold<=0;rms_hold<=0;peak_hold<=0;zcr_hold<=0;soc_hold<=0;errors_hold<=0;drops_hold<=0;
   tx_valid<=0;tx_length<=0;dropped_blocks<=0;
  end else begin
   if(status_tick)status_pending<=1;
   if(in_valid)begin
    if(pcm_n==0)pcm_collect<=!pcm_ready[capture_bank];
    if(pcm_accept)begin
     if(pcm_n==0||config_changed)begin pcm_stamp[capture_bank]<=sample_index;pcm_config[capture_bank]<=config_seq;end
     if(pcm_n==127&&!config_changed)pcm_ready[capture_bank]<=1;
    end else if(pcm_n==127)dropped_blocks<=dropped_blocks+1'b1;
    pcm_n<=pcm_n+1'b1;
    if(pcm_n==127)capture_bank<=~capture_bank;
    if(config_changed)begin
     pcm_n<=1;capture_bank<=capture_bank;pcm_ready[capture_bank]<=0;
     dropped_blocks<=dropped_blocks+1'b1;
    end
   end
   if(bin_valid)begin
    if(bin_index==0)begin
     spec_collect<=!spec_ready;
     if(!spec_ready)begin spec_stamp<=fft_stamp;spec_config<=fft_config;end
    end
    if(bin_index==512)begin
     if(!spec_ready&&spec_collect)spec_ready<=1;
     else dropped_blocks<=dropped_blocks+1'b1;
     spec_collect<=0;
    end
   end
   case(state)
    0:if(status_pending||(stream_enable&&((|pcm_ready)||spec_ready)))begin
     status_packet<=status_pending;status_hold<=status_words;
     spectrum_packet<=!status_pending&&spec_ready;packet_bank<=chosen_bank;
     stamp<=status_pending?sample_index:(spec_ready?spec_stamp:pcm_stamp[chosen_bank]);
     cfg<=status_pending?config_seq:(spec_ready?spec_config:pcm_config[chosen_bank]);
     flags_hold<=flags;event_hold<=event_active;rms_hold<=rms;peak_hold<=peak;zcr_hold<=zcr;
     soc_hold<=battery_soc;errors_hold<=net_errors[7:0];drops_hold<=dropped_blocks[7:0];
     tx_length<=status_pending?(32+STATUS_WORDS*4):(spec_ready?16'd1056:16'd544);n<=0;state<=1;
    end
    1:state<=2; // synchronous capture-memory read; packet address n is stable
    2:begin
     n<=n+1'b1;state<=1;
     if(n+1==tx_length)begin
      state<=3;tx_valid<=1;
      if(!status_packet)begin if(spectrum_packet)spec_ready<=0;else pcm_ready[packet_bank]<=0;end
     end
    end
    3:if(tx_done)begin
     tx_valid<=0;sequence_number<=sequence_number+1'b1;
     if(status_packet)status_pending<=status_tick;
     state<=0;
    end
   endcase
  end
endmodule
