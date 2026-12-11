module quadrature_encoder (
    input  wire       clk_i,
    input  wire       rst_n_i,
    input  wire       enc_a_i,
    input  wire       enc_b_i,
    output reg signed [1:0] delta_o
);
    reg a_ff1, a_ff2, b_ff1, b_ff2;
    reg [1:0] state_d;
    reg [1:0] state_now;

    always @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) begin
            a_ff1 <= 1'b0;
            a_ff2 <= 1'b0;
            b_ff1 <= 1'b0;
            b_ff2 <= 1'b0;
            state_d <= 2'b00;
            delta_o <= 2'sd0;
        end else begin
            a_ff1 <= enc_a_i;
            a_ff2 <= a_ff1;
            b_ff1 <= enc_b_i;
            b_ff2 <= b_ff1;
            state_now = {a_ff2, b_ff2};
            delta_o <= 2'sd0;

            case ({state_d, state_now})
                4'b0001, 4'b0111, 4'b1110, 4'b1000: delta_o <= 2'sd1;
                4'b0010, 4'b1011, 4'b1101, 4'b0100: delta_o <= -2'sd1;
                default: delta_o <= 2'sd0;
            endcase
            state_d <= state_now;
        end
    end
endmodule
