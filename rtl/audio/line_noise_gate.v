// Idle noise gate. Thresholds are BASE_THRESHOLD * {1,2,4}; level 0=off.
// Hysteresis and a 50 ms hold preserve crossings/tails. Q8 gain opens in
// 16 samples and closes in 1024 samples (~21 ms at 48.828 kHz).
// The disabled path is bit exact; raw telemetry is taken before this module.
module line_noise_gate #(
    parameter integer EXTERNAL_DETECTOR=0,
    parameter integer BASE_THRESHOLD=16,
    parameter integer HOLD_SAMPLES=2442,
    parameter integer RELEASE_DIV=4
)(
    input clk,rst_n,in_valid,
    input signed [15:0] in_sample,
    input enable,
    input [1:0] level,
    output reg out_valid,
    output reg signed [15:0] out_sample,
    output reg opened,
    input [15:0] detector_magnitude
);
    reg enabled_q;
    reg [1:0] level_q;
    reg [15:0] hold_count,hold_next;
    reg [8:0] gain,gain_next;
    reg [1:0] release_count,release_next;
    reg open_next;
    wire active=enable&&level!=0;
    wire [15:0] sample_magnitude=in_sample[15]?(~in_sample+16'd1):in_sample;
    wire [15:0] magnitude=EXTERNAL_DETECTOR?detector_magnitude:sample_magnitude;
    wire [15:0] threshold=level==1?BASE_THRESHOLD:level==2?BASE_THRESHOLD*2:BASE_THRESHOLD*4;
    always @* begin
        hold_next=hold_count;gain_next=gain;
        release_next=release_count;open_next=opened;
        if(!active)begin
            hold_next=0;gain_next=256;release_next=0;open_next=0;
        end else begin
            if(!enabled_q||level_q!=level)begin
                hold_next=0;gain_next=0;release_next=0;open_next=0;
            end
            if(magnitude>=threshold)begin open_next=1;hold_next=HOLD_SAMPLES;end
            else if(open_next)begin
                if(magnitude>=(threshold>>1))hold_next=HOLD_SAMPLES;
                else if(hold_next!=0)hold_next=hold_next-1'b1;
                else open_next=0;
            end
            if(open_next)begin
                release_next=0;
                if(gain_next<=240)gain_next=gain_next+9'd16;
                else gain_next=256;
            end else if(gain_next!=0)begin
                if(release_next==RELEASE_DIV-1)begin
                    release_next=0;gain_next=gain_next-1'b1;
                end else release_next=release_next+1'b1;
            end else release_next=0;
        end
    end

    reg product_valid;
    reg signed [25:0] product;
    wire signed [25:0] rounded=product+26'sd128;
    always @(posedge clk or negedge rst_n)
        if(!rst_n)begin
            enabled_q<=0;level_q<=0;hold_count<=0;gain<=0;
            release_count<=0;opened<=0;product_valid<=0;product<=0;
            out_valid<=0;out_sample<=0;
        end else begin
            product_valid<=in_valid;out_valid<=product_valid;
            if(in_valid)begin
                enabled_q<=active;level_q<=level;hold_count<=hold_next;
                gain<=gain_next;release_count<=release_next;opened<=open_next;
                product<=$signed(in_sample)*$signed({1'b0,gain_next});
            end
            if(product_valid)out_sample<=rounded>>>8;
        end
endmodule
