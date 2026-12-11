// Independent 128-sample PCM and 513-bin spectrum mailboxes. Network stalls
// drop entire blocks; audio never stalls. Packets include their first sample.
module telemetry(input clk,rst_n,stream_enable,in_valid,input [15:0] raw,processed,
 input [63:0] sample_index,input [31:0] config_seq,
 input bin_valid,input [9:0] bin_index,input [31:0] bin_power,input [63:0] fft_stamp,input [31:0] fft_config,
 input [15:0] rms,peak,zcr,input event_active,input [31:0] event_count,net_errors,
 input [15:0] battery_soc,input [7:0] flags,input status_tick,input [639:0] status_words,
 output reg tx_valid,output reg [15:0] tx_length,input tx_done,
 input [10:0] tx_addr,output [7:0] tx_data,output reg [31:0] dropped_blocks);
 reg [7:0] packet[0:1055];reg [31:0] pcm[0:255];reg [31:0] spectrum[0:512];
 reg [6:0] pcm_n;reg [1:0] pcm_ready;reg spec_ready,capture_bank,packet_bank;
 reg [63:0] pcm_stamp[0:1];reg [63:0] spec_stamp;
 reg [31:0] pcm_config[0:1];reg [31:0] spec_config,sequence_number;
 reg [3:0] state;reg [10:0] n;reg spectrum_packet,status_packet,status_pending;
 reg [639:0] status_hold;reg spec_collect;
 reg [31:0] word;reg [63:0] stamp;reg [31:0] cfg;
 assign tx_data=packet[tx_addr];
 wire chosen_bank=pcm_ready[1]&&(!pcm_ready[0]||pcm_stamp[1]<pcm_stamp[0]);
 always @* begin
  word=0;
  if(n>=32)begin
   if(status_packet)word=status_hold>>(((n-32)>>2)*32);
   else word=pcm[(packet_bank?128:0)+((n-32)>>2)];
  end
 end
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin
   pcm_n<=0;pcm_ready<=0;spec_ready<=0;capture_bank<=0;packet_bank<=0;
   pcm_stamp[0]<=0;pcm_stamp[1]<=0;spec_stamp<=0;pcm_config[0]<=0;pcm_config[1]<=0;spec_config<=0;
   sequence_number<=0;state<=0;n<=0;spectrum_packet<=0;status_packet<=0;status_pending<=0;status_hold<=0;spec_collect<=0;
   tx_valid<=0;tx_length<=0;dropped_blocks<=0;stamp<=0;cfg<=0;
  end else begin
   if(status_tick)status_pending<=1;
   if(in_valid)begin
    if(!pcm_ready[capture_bank])begin
     pcm[{capture_bank,pcm_n}]<={raw,processed};
     if(pcm_n==0)begin pcm_stamp[capture_bank]<=sample_index;pcm_config[capture_bank]<=config_seq;end
     if(pcm_n==127)pcm_ready[capture_bank]<=1;
    end else if(pcm_n==127)dropped_blocks<=dropped_blocks+1'b1;
    pcm_n<=pcm_n+1'b1;
    if(pcm_n==127)capture_bank<=~capture_bank;
    if(!pcm_ready[capture_bank]&&pcm_n!=0&&pcm_config[capture_bank]!=config_seq)begin
     pcm[{capture_bank,7'd0}]<={raw,processed};pcm_n<=1;
     pcm_stamp[capture_bank]<=sample_index;pcm_config[capture_bank]<=config_seq;
     pcm_ready[capture_bank]<=0;capture_bank<=capture_bank;
     dropped_blocks<=dropped_blocks+1'b1;
    end
   end
   if(bin_valid)begin
    if(bin_index==0)spec_collect<=!spec_ready;
    if(!spec_ready&&(spec_collect||bin_index==0))begin
     spectrum[bin_index]<=bin_power;
     if(bin_index==0)begin spec_stamp<=fft_stamp;spec_config<=fft_config;end
     if(bin_index==512)spec_ready<=1;
    end else if(bin_index==512)dropped_blocks<=dropped_blocks+1'b1;
   end
   case(state)
    0:if(status_pending||(stream_enable&&((|pcm_ready)||spec_ready)))begin
     status_packet<=status_pending;status_hold<=status_words;
     spectrum_packet<=!status_pending&&spec_ready;
     packet_bank<=chosen_bank;
     stamp<=status_pending?sample_index:(spec_ready?spec_stamp:pcm_stamp[chosen_bank]);
     cfg<=status_pending?config_seq:(spec_ready?spec_config:pcm_config[chosen_bank]);
     // Spectrum transmits bins 0,2,...510. Keep exact mapping in protocol.
     tx_length<=status_pending?16'd112:(spec_ready?16'd1056:16'd544);n<=0;state<=1;
    end
    1:begin
     case(n)
      0:packet[n]<=8'h47;1:packet[n]<=8'h31;2:packet[n]<=8'h41;3:packet[n]<=8'h31;
      4:packet[n]<=1;5:packet[n]<=status_packet?3:(spectrum_packet?2:1);6:packet[n]<=flags;7:packet[n]<={7'd0,event_active};
      8,9,10,11:packet[n]<=sequence_number>>(8*(11-n));
      12,13,14,15,16,17,18,19:packet[n]<=stamp>>(8*(19-n));
      20,21,22,23:packet[n]<=cfg>>(8*(23-n));
      24:packet[n]<=rms[15:8];25:packet[n]<=rms[7:0];26:packet[n]<=peak[15:8];27:packet[n]<=peak[7:0];
      28:packet[n]<=zcr[7:0];29:packet[n]<=battery_soc[15:8];
      30:packet[n]<=dropped_blocks[7:0];31:packet[n]<=net_errors[7:0];
      default:if(spectrum_packet)begin
       // Use every second bin in this compact packet, exact bin mapping 2*k.
       case(n[1:0])
        0:packet[n]<=spectrum[((n-32)>>2)*2][31:24];
        1:packet[n]<=spectrum[((n-32)>>2)*2][23:16];
        2:packet[n]<=spectrum[((n-32)>>2)*2][15:8];
        3:packet[n]<=spectrum[((n-32)>>2)*2][7:0];
       endcase
      end else case(n[1:0])
       0:packet[n]<=word[31:24];1:packet[n]<=word[23:16];2:packet[n]<=word[15:8];3:packet[n]<=word[7:0];
      endcase
     endcase
     n<=n+1'b1;
     if(n+1==tx_length)begin
      state<=2;tx_valid<=1;
      // Packet RAM is now immutable; capture RAM can be reused during SPI TX.
      if(!status_packet)begin if(spectrum_packet)spec_ready<=0;else pcm_ready[packet_bank]<=0;end
     end
    end
    2:if(tx_done)begin
     tx_valid<=0;sequence_number<=sequence_number+1'b1;
     if(status_packet)status_pending<=0;
     state<=0;
    end
   endcase
  end
endmodule
