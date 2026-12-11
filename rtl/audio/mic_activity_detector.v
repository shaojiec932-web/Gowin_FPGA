// 128-sample mean absolute envelope rejects isolated low-level spikes.
// Return twice the mean for the soft expander. Large transients
// open immediately so a clap need not wait for the next 2.62 ms block boundary.
module mic_activity_detector(
    input clk,rst_n,in_valid,input signed [15:0] sample,
    input enable,input [1:0] level,
    output [15:0] activity
);
    reg active_q;reg [1:0] level_q;
    reg [6:0] count;
    reg [22:0] accumulated;
    reg [15:0] envelope;
    wire active=enable&&level!=0;
    wire fresh=!active_q||level_q!=level;
    wire [15:0] magnitude=sample[15]?(~sample+16'd1):sample;
    wire [23:0] sum={1'b0,accumulated}+{8'd0,magnitude};
    assign activity=!active?0:magnitude>=1024?16'hffff:fresh?0:envelope;
    always @(posedge clk or negedge rst_n)
        if(!rst_n)begin active_q<=0;level_q<=0;count<=0;accumulated<=0;envelope<=0;end
        else if(in_valid)begin
            active_q<=active;level_q<=level;
            if(!active)begin count<=0;accumulated<=0;envelope<=0;end
            else if(fresh)begin count<=1;accumulated<=magnitude;envelope<=0;end
            else if(count==127)begin
                count<=0;accumulated<=0;
                envelope<=sum[23:22]!=0?16'hffff:sum[21:6];
            end else begin count<=count+1'b1;accumulated<=sum[22:0];end
        end
endmodule
