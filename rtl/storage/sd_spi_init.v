// SD memory card SPI-mode power-up and initialization (CMD0/CMD8/ACMD41/CMD58).
// The block/data path is intentionally separate from this card-detection core.
module sd_spi_init #(
    parameter integer CLK_HZ=50000000,
    parameter integer SPI_HZ=400000,
    parameter integer RESPONSE_POLLS=8,
    parameter integer ACMD41_TRIES=100
)(
    input clk,
    input rst_n,
    input sd_miso_i,
    output reg sd_cs_n_o,
    output reg sd_sck_o,
    output reg sd_mosi_o,
    output reg init_done_o,
    output reg card_ready_o,
    output reg high_capacity_o,
    output reg init_error_o
);
    localparam integer HALF_PERIOD=(CLK_HZ/(SPI_HZ*2))<1?1:(CLK_HZ/(SPI_HZ*2));
    localparam [4:0] POWER_START=0,POWER_WAIT=1,CMD_SETUP=2,CMD_SEND=3,
        RESPONSE_START=4,RESPONSE_WAIT=5,EXTRA_START=6,EXTRA_WAIT=7,
        COMPLETE=8,FAILED=9;

    reg [4:0] state;
    reg [3:0] power_bytes;
    reg [2:0] command_phase;
    reg [2:0] command_byte;
    reg [2:0] response_poll;
    reg [2:0] extra_byte;
    reg [7:0] acmd41_count;
    reg card_v2;
    reg [47:0] command_shift;

    reg byte_start,byte_busy,byte_done;
    reg [7:0] byte_tx,byte_rx;
    reg [7:0] tx_shift,rx_shift;
    reg [2:0] bit_count;
    reg half_phase;
    reg [15:0] divider_count;

    // SPI mode 0: sample MISO on rising edges and update MOSI on falling edges.
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n)begin
            byte_busy<=0;byte_done<=0;byte_rx<=8'hff;
            tx_shift<=8'hff;rx_shift<=0;bit_count<=0;half_phase<=0;
            divider_count<=0;sd_sck_o<=0;sd_mosi_o<=1;
        end else begin
            byte_done<=0;
            if(byte_start&&!byte_busy)begin
                byte_busy<=1;bit_count<=0;half_phase<=0;divider_count<=0;
                tx_shift<=byte_tx;rx_shift<=0;sd_sck_o<=0;sd_mosi_o<=byte_tx[7];
            end else if(byte_busy)begin
                if(divider_count>=HALF_PERIOD-1)begin
                    divider_count<=0;
                    if(!half_phase)begin
                        sd_sck_o<=1;rx_shift<={rx_shift[6:0],sd_miso_i};half_phase<=1;
                    end else begin
                        sd_sck_o<=0;half_phase<=0;
                        if(bit_count==7)begin
                            byte_busy<=0;byte_done<=1;byte_rx<=rx_shift;sd_mosi_o<=1;
                        end else begin
                            bit_count<=bit_count+1'b1;
                            tx_shift<={tx_shift[6:0],1'b1};sd_mosi_o<=tx_shift[6];
                        end
                    end
                end else divider_count<=divider_count+1'b1;
            end
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if(!rst_n)begin
            state<=POWER_START;power_bytes<=0;command_phase<=0;command_byte<=0;
            response_poll<=0;extra_byte<=0;acmd41_count<=0;card_v2<=0;
            command_shift<=0;byte_start<=0;byte_tx<=8'hff;
            sd_cs_n_o<=1;init_done_o<=0;card_ready_o<=0;
            high_capacity_o<=0;init_error_o<=0;
        end else begin
            byte_start<=0;
            case(state)
                POWER_START:begin
                    sd_cs_n_o<=1;
                    if(!byte_busy)begin byte_tx<=8'hff;byte_start<=1;state<=POWER_WAIT;end
                end
                POWER_WAIT:if(byte_done)begin
                    if(power_bytes==9)begin
                        power_bytes<=0;sd_cs_n_o<=0;command_phase<=0;state<=CMD_SETUP;
                    end else begin power_bytes<=power_bytes+1'b1;state<=POWER_START;end
                end
                CMD_SETUP:begin
                    command_byte<=0;response_poll<=0;
                    case(command_phase)
                        0:command_shift<=48'h400000000095; // CMD0, required CRC
                        1:command_shift<=48'h48000001aa87; // CMD8, 2.7-3.6 V and check pattern
                        2:command_shift<=48'h770000000001; // CMD55
                        3:command_shift<=card_v2?48'h694000000001:48'h690000000001; // ACMD41
                        default:command_shift<=48'h7a0000000001; // CMD58
                    endcase
                    state<=CMD_SEND;
                end
                CMD_SEND:if(!byte_busy)begin
                    byte_tx<=command_shift[47:40];byte_start<=1;
                    command_shift<={command_shift[39:0],8'hff};
                    if(command_byte==5)state<=RESPONSE_START;
                    else command_byte<=command_byte+1'b1;
                end
                RESPONSE_START:if(!byte_busy)begin
                    byte_tx<=8'hff;byte_start<=1;state<=RESPONSE_WAIT;
                end
                RESPONSE_WAIT:if(byte_done)begin
                    if(byte_rx[7])begin
                        if(response_poll>=RESPONSE_POLLS-1)state<=FAILED;
                        else begin response_poll<=response_poll+1'b1;state<=RESPONSE_START;end
                    end else case(command_phase)
                        0:if(byte_rx==8'h01)begin command_phase<=1;state<=CMD_SETUP;end else state<=FAILED;
                        1:if(byte_rx==8'h05)begin card_v2<=0;command_phase<=2;state<=CMD_SETUP;end
                          else if(byte_rx==8'h01)begin card_v2<=1;extra_byte<=0;state<=EXTRA_START;end
                          else state<=FAILED;
                        2:if(byte_rx==8'h00||byte_rx==8'h01)begin command_phase<=3;state<=CMD_SETUP;end else state<=FAILED;
                        3:if(byte_rx==8'h00)begin command_phase<=4;state<=CMD_SETUP;end
                          else if(byte_rx==8'h01&&acmd41_count<ACMD41_TRIES)begin
                              acmd41_count<=acmd41_count+1'b1;command_phase<=2;state<=CMD_SETUP;
                          end else state<=FAILED;
                        default:if(byte_rx==8'h00)begin extra_byte<=0;state<=EXTRA_START;end else state<=FAILED;
                    endcase
                end
                EXTRA_START:if(!byte_busy)begin
                    byte_tx<=8'hff;byte_start<=1;state<=EXTRA_WAIT;
                end
                EXTRA_WAIT:if(byte_done)begin
                    if(command_phase==4&&extra_byte==0)high_capacity_o<=byte_rx[6];
                    if(extra_byte==3)begin
                        if(command_phase==1&&byte_rx!=8'haa)state<=FAILED;
                        else if(command_phase==1)begin command_phase<=2;state<=CMD_SETUP;end
                        else state<=COMPLETE;
                    end else begin extra_byte<=extra_byte+1'b1;state<=EXTRA_START;end
                end
                COMPLETE:begin
                    // SCK and MOSI belong exclusively to the byte engine,
                    // which already returns them to mode-0 idle at byte end.
                    sd_cs_n_o<=1;
                    init_done_o<=1;card_ready_o<=1;state<=COMPLETE;
                end
                FAILED:begin
                    sd_cs_n_o<=1;
                    init_done_o<=1;card_ready_o<=0;init_error_o<=1;state<=FAILED;
                end
                default:state<=FAILED;
            endcase
        end
    end
endmodule
