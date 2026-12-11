// 115200-8-N-1 UART link between the GW2A FPGA and the G1 GD32.
// GD32 -> FPGA:  A5 5A 01 seq ack_flags echo_status_seq crc8
// FPGA -> GD32:  A5 5A 81 seq status_flags cfg_value crc8
// CRC-8/ATM (poly 0x07, init 0), over type, seq, flags, value.
module uart_gd32_link #(
 parameter integer CLK_HZ=50000000,
 parameter integer BAUD=115200,
 parameter integer STATUS_PERIOD_MS=100,
 parameter integer COMMAND_TIMEOUT_MS=1000
)(input clk,rst_n,input rx_i,output tx_o,
 input mic_active_i,input [1:0] filter_i,input [2:0] attenuation_i,
 input net_initialized_i,link_up_i,event_active_i,
 input remote_mode_i,net_reset_n_i,audio_ready_i,mute_i,bypass_i,
 output reg mcu_reset_low_o,output reg uart_alive_o);
 localparam integer CLKS_PER_BIT=CLK_HZ/BAUD;
 localparam integer HALF_BIT=CLKS_PER_BIT/2;
 localparam integer STATUS_DIV=(CLK_HZ/1000)*STATUS_PERIOD_MS;
 localparam integer TIMEOUT_DIV=(CLK_HZ/1000)*COMMAND_TIMEOUT_MS;

 // Asynchronous input synchronizer.
 (* ASYNC_REG="TRUE" *) reg rx_meta,rx_sync;
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin rx_meta<=1'b1;rx_sync<=1'b1;end
  else begin rx_meta<=rx_i;rx_sync<=rx_meta;end

 // 8-N-1 receiver, sampling each bit at its center.
 reg [1:0] rx_state;
 reg [31:0] rx_timer;
 reg [2:0] rx_bit;
 reg [7:0] rx_shift,rx_byte;
 reg rx_valid;
 localparam RX_IDLE=0,RX_START=1,RX_DATA=2,RX_STOP=3;
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin
   rx_state<=RX_IDLE;rx_timer<=0;rx_bit<=0;rx_shift<=0;rx_byte<=0;rx_valid<=0;
  end else begin
   rx_valid<=0;
   case(rx_state)
    RX_IDLE:if(!rx_sync)begin rx_state<=RX_START;rx_timer<=0;end
    RX_START:if(rx_timer>=HALF_BIT-1)begin
     rx_timer<=0;
     if(!rx_sync)begin rx_state<=RX_DATA;rx_bit<=0;end else rx_state<=RX_IDLE;
    end else rx_timer<=rx_timer+1'b1;
    RX_DATA:if(rx_timer>=CLKS_PER_BIT-1)begin
     rx_timer<=0;rx_shift[rx_bit]<=rx_sync;
     if(rx_bit==7)rx_state<=RX_STOP;else rx_bit<=rx_bit+1'b1;
    end else rx_timer<=rx_timer+1'b1;
    RX_STOP:if(rx_timer>=CLKS_PER_BIT-1)begin
     rx_timer<=0;rx_state<=RX_IDLE;
     if(rx_sync)begin rx_byte<=rx_shift;rx_valid<=1;end
    end else rx_timer<=rx_timer+1'b1;
    default:rx_state<=RX_IDLE;
   endcase
  end

 // Sliding frame window recovers after a dropped/inserted byte, even when
 // the next valid header arrives inside a truncated frame.
 reg [47:0] rx_window;
 reg [31:0] age_cycles;
 function [7:0] crc8_step;
  input [7:0] c;input [7:0] d;reg [7:0] t;integer i;
  begin t=c^d;for(i=0;i<8;i=i+1)t=t[7]?(t<<1)^8'h07:t<<1;crc8_step=t;end
 endfunction
 wire [7:0] command_crc=crc8_step(crc8_step(crc8_step(crc8_step(0,
  rx_window[31:24]),rx_window[23:16]),rx_window[15:8]),rx_window[7:0]);
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin
   rx_window<=0;mcu_reset_low_o<=1;uart_alive_o<=0;age_cycles<=0;
  end else begin
   if(age_cycles>=TIMEOUT_DIV-1)begin age_cycles<=TIMEOUT_DIV;uart_alive_o<=0;end
   else age_cycles<=age_cycles+1'b1;
   if(rx_valid)begin
    rx_window<={rx_window[39:0],rx_byte};
    if(rx_window[47:32]==16'ha55a&&rx_window[31:24]==8'h01&&
       rx_window[15:10]==0&&rx_byte==command_crc)begin
     mcu_reset_low_o<=rx_window[9];uart_alive_o<=rx_window[8];age_cycles<=0;
    end
   end
  end

 // Byte transmitter. The packet sequencer below only starts a new byte once
 // the previous byte has completed, so no FIFO or software timing assumption
 // is hidden in this bridge.
 reg [7:0] tx_data;
 reg tx_start;
 wire tx_busy;
 uart_tx_byte #(.CLK_HZ(CLK_HZ),.BAUD(BAUD)) tx_byte(
  .clk(clk),.rst_n(rst_n),.start_i(tx_start),.data_i(tx_data),.tx_o(tx_o),.busy_o(tx_busy));
 reg [7:0] frame[0:6];
 reg [2:0] tx_index,tx_state;
 reg [31:0] status_timer;
 reg [7:0] status_seq;
 reg [7:0] status_flags,status_value,status_crc;
 localparam TX_IDLE=0,TX_LAUNCH=1,TX_WAIT_START=2,TX_WAIT_END=3;
 always @* begin
  status_flags={audio_ready_i,~net_reset_n_i,uart_alive_o,event_active_i,
                link_up_i,net_initialized_i,remote_mode_i,mic_active_i};
  status_value={1'b0,attenuation_i,filter_i,mute_i,bypass_i};
  status_crc=crc8_step(crc8_step(crc8_step(crc8_step(8'h00,8'h81),status_seq),
                 status_flags),status_value);
 end
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin
   tx_start<=0;tx_data<=8'hff;tx_index<=0;tx_state<=TX_IDLE;status_timer<=0;status_seq<=0;
   frame[0]<=0;frame[1]<=0;frame[2]<=0;frame[3]<=0;frame[4]<=0;frame[5]<=0;frame[6]<=0;
  end else begin
   tx_start<=0;
   case(tx_state)
    TX_IDLE:if(status_timer>=STATUS_DIV-1)begin
     status_timer<=0;
     frame[0]<=8'ha5;frame[1]<=8'h5a;frame[2]<=8'h81;frame[3]<=status_seq;
     frame[4]<=status_flags;frame[5]<=status_value;frame[6]<=status_crc;
     status_seq<=status_seq+1'b1;tx_index<=0;tx_state<=TX_LAUNCH;
    end else status_timer<=status_timer+1'b1;
    TX_LAUNCH:if(!tx_busy)begin tx_data<=frame[tx_index];tx_start<=1;tx_state<=TX_WAIT_START;end
    TX_WAIT_START:if(tx_busy)tx_state<=TX_WAIT_END;
    TX_WAIT_END:if(!tx_busy)begin
     if(tx_index==6)tx_state<=TX_IDLE;
     else begin tx_index<=tx_index+1'b1;tx_state<=TX_LAUNCH;end
    end
    default:tx_state<=TX_IDLE;
   endcase
  end
endmodule

module uart_tx_byte #(parameter integer CLK_HZ=50000000,BAUD=115200)(
 input clk,rst_n,start_i,input [7:0] data_i,output reg tx_o,output reg busy_o);
 localparam integer CLKS_PER_BIT=CLK_HZ/BAUD;
 reg [31:0] timer;reg [2:0] bit_index;reg [7:0] shift;reg [1:0] state;
 localparam IDLE=0,START=1,DATA=2,STOP=3;
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin timer<=0;bit_index<=0;shift<=0;state<=IDLE;tx_o<=1;busy_o<=0;end
  else case(state)
   IDLE:begin tx_o<=1;busy_o<=0;timer<=0;if(start_i)begin shift<=data_i;tx_o<=0;busy_o<=1;state<=START;end end
   START:if(timer>=CLKS_PER_BIT-1)begin timer<=0;state<=DATA;bit_index<=0;tx_o<=shift[0];end else timer<=timer+1'b1;
   DATA:if(timer>=CLKS_PER_BIT-1)begin
    timer<=0;
    if(bit_index==7)begin state<=STOP;tx_o<=1;end
    else begin shift<=shift>>1;bit_index<=bit_index+1'b1;tx_o<=shift[1];end
   end else timer<=timer+1'b1;
   STOP:if(timer>=CLKS_PER_BIT-1)begin timer<=0;state<=IDLE;busy_o<=0;tx_o<=1;end else timer<=timer+1'b1;
   default:begin state<=IDLE;tx_o<=1;busy_o<=0;end
  endcase
endmodule
