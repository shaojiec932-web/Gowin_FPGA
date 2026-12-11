// First-order microphone high/low-pass filters, Q12 state at the sample rate.
// Light: HP ~61 Hz / LP ~13.18 kHz; medium: ~122 Hz / ~8.32 kHz;
// strong: ~247 Hz / ~5.62 kHz. Off/Line/tone are bit exact.
// Separate clock stages keep the arithmetic away from the video critical path.
module mic_conditioner(
    input clk,rst_n,in_valid,
    input signed [15:0] in_sample,
    input enable,input [1:0] level,
    output reg out_valid,output reg signed [15:0] out_sample
);
    reg active_q;reg [1:0] level_q;
    reg signed [31:0] previous_x,hp_state,lp_state;
    reg signed [31:0] hp_pipe,lp_pipe;
    reg hp_valid,lp_valid,hp_active,hp_fresh;
    reg [1:0] hp_level;
    wire active=enable&&level!=0;
    wire signed [31:0] x=$signed(in_sample)*32'sd4096;
    wire fresh=!active_q||level_q!=level;
    wire [3:0] hp_shift=level==1?7:level==2?6:5;
    wire signed [31:0] hp_next=hp_state+x-previous_x-(hp_state>>>hp_shift);
    wire signed [31:0] difference=hp_pipe-lp_state;
    wire signed [31:0] lp_step=hp_level==1?
        difference-(difference>>>2):hp_level==2?
        (difference>>>1)+(difference>>>3):(difference>>>1);
    wire signed [31:0] lp_next=lp_state+lp_step;
    wire signed [31:0] rounded=lp_pipe+32'sd2048;
    wire signed [31:0] quantized=rounded>>>12;
    always @(posedge clk or negedge rst_n)
        if(!rst_n)begin
            active_q<=0;level_q<=0;previous_x<=0;hp_state<=0;lp_state<=0;
            hp_pipe<=0;lp_pipe<=0;hp_valid<=0;lp_valid<=0;
            hp_active<=0;hp_level<=0;hp_fresh<=0;out_valid<=0;out_sample<=0;
        end else begin
            hp_valid<=in_valid;lp_valid<=hp_valid;out_valid<=lp_valid;
            if(in_valid)begin
                active_q<=active;level_q<=level;previous_x<=x;
                hp_active<=active;hp_level<=level;hp_fresh<=fresh;
                if(!active)begin hp_state<=0;hp_pipe<=x;end
                else if(fresh)begin hp_state<=0;hp_pipe<=0;end
                else begin hp_state<=hp_next;hp_pipe<=hp_next;end
            end
            if(hp_valid)begin
                if(!hp_active)begin lp_state<=0;lp_pipe<=hp_pipe;end
                else if(hp_fresh)begin lp_state<=0;lp_pipe<=0;end
                else begin lp_state<=lp_next;lp_pipe<=lp_next;end
            end
            if(lp_valid)begin
                if(quantized>32767)out_sample<=32767;
                else if(quantized< -32768)out_sample<=-32768;
                else out_sample<=quantized[15:0];
            end
        end
endmodule
