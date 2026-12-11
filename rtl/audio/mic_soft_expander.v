// Gradual microphone suppression. Activity is twice the 128-sample mean
// absolute amplitude. Mean <=8 uses a nonzero floor; mean >=24 is unity.
// Between those levels the gain rises linearly. Thus quiet useful sounds
// remain present instead of being cut by a binary gate. Q8 floor gains are
// 1/4, 3/16 and 1/8. Full-level activity holds unity for 100 ms.
module mic_soft_expander #(
    parameter integer HOLD_SAMPLES=4883
)(
    input clk,rst_n,in_valid,
    input signed [15:0] in_sample,
    input enable,input [1:0] level,
    output reg out_valid,output reg signed [15:0] out_sample,
    output reg opened,input [15:0] activity
);
    reg active_q;reg [1:0] level_q;
    reg [15:0] hold_count,hold_next;
    reg [8:0] gain,gain_next;
    reg [1:0] release_count,release_next;
    wire active=enable&&level!=0;
    wire fresh=!active_q||level_q!=level;
    wire [8:0] floor_gain=level==1?9'd64:level==2?9'd48:9'd32;
    // delta is used only inside the 16..48 knee, so it is 1..31.
    wire [8:0] delta={3'd0,activity[5:0]}-9'd16;
    wire [8:0] knee=level==1?9'd64+(delta<<2)+(delta<<1):
                    level==2?9'd48+(delta<<2)+(delta<<1)+(delta>>1):
                             9'd32+(delta<<3)-delta;
    wire [8:0] envelope_gain=activity>=48?9'd256:
                              activity<=16?floor_gain:knee;
    reg [8:0] target,initial_gain;
    always @* begin
        hold_next=hold_count;gain_next=gain;release_next=release_count;
        target=256;initial_gain=gain;
        if(!active)begin
            hold_next=0;gain_next=256;release_next=0;
        end else begin
            if(fresh)begin hold_next=0;initial_gain=floor_gain;release_next=0;end
            if(activity>=48)hold_next=HOLD_SAMPLES;
            else if(hold_next!=0)hold_next=hold_next-1'b1;
            target=hold_next!=0?9'd256:envelope_gain;
            gain_next=initial_gain;
            if(target>initial_gain)begin
                release_next=0;
                if(target-initial_gain>16)gain_next=initial_gain+9'd16;
                else gain_next=target;
            end else if(target<initial_gain)begin
                if(release_next==3)begin
                    release_next=0;gain_next=initial_gain-1'b1;
                end else release_next=release_next+1'b1;
            end else release_next=0;
        end
    end
    reg product_valid;reg signed [25:0] product;
    wire signed [25:0] rounded=product+26'sd128;
    always @(posedge clk or negedge rst_n)
        if(!rst_n)begin
            active_q<=0;level_q<=0;hold_count<=0;gain<=0;release_count<=0;
            opened<=0;product_valid<=0;product<=0;out_valid<=0;out_sample<=0;
        end else begin
            product_valid<=in_valid;out_valid<=product_valid;
            if(in_valid)begin
                active_q<=active;level_q<=level;hold_count<=hold_next;
                gain<=gain_next;release_count<=release_next;
                opened<=active&&target==256;
                product<=$signed(in_sample)*$signed({1'b0,gain_next});
            end
            if(product_valid)out_sample<=rounded>>>8;
        end
endmodule
