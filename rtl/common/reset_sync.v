module reset_sync #(
    parameter integer STAGES = 2
) (
    input  wire clk_i,
    input  wire rst_n_i,
    output wire rst_n_o
);
    reg [STAGES-1:0] sync_ff;

    always @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i)
            sync_ff <= {STAGES{1'b0}};
        else
            sync_ff <= {sync_ff[STAGES-2:0], 1'b1};
    end

    assign rst_n_o = sync_ff[STAGES-1];
endmodule
