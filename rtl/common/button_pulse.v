module button_pulse #(
    parameter integer DEBOUNCE_CYCLES = 1024
) (
    input  wire clk_i,
    input  wire rst_n_i,
    input  wire button_n_i,
    output reg  pulse_o
);
    reg sync_ff1;
    reg sync_ff2;
    reg stable_n;
    reg [31:0] count;

    always @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) begin
            sync_ff1 <= 1'b1;
            sync_ff2 <= 1'b1;
            stable_n <= 1'b1;
            count <= 32'd0;
            pulse_o <= 1'b0;
        end else begin
            sync_ff1 <= button_n_i;
            sync_ff2 <= sync_ff1;
            pulse_o <= 1'b0;

            if (sync_ff2 == stable_n) begin
                count <= 32'd0;
            end else if (count >= DEBOUNCE_CYCLES - 1) begin
                /* A press is the stable high-to-low transition. */
                if (stable_n && !sync_ff2)
                    pulse_o <= 1'b1;
                stable_n <= sync_ff2;
                count <= 32'd0;
            end else begin
                count <= count + 1'b1;
            end
        end
    end
endmodule
