module board_power_status #(
    parameter integer CLK_HZ = 50000000,
    parameter integer LOW_SOC_PERCENT = 15,
    parameter integer CHARGE_HALF_PERIOD_CYCLES = CLK_HZ / 2,
    parameter integer LOW_ALARM_CYCLES = CLK_HZ * 2,
    parameter integer ENCODER_CLICK_CYCLES = CLK_HZ / 20
)(
    input clk,
    input rst_n,
    input gauge_valid,
    input [15:0] vcell,
    input [15:0] soc,
    input bat_alert_n,
    input chg_stat_n,
    input dc_present_n,
    input pwr_good,
    input encoder_ack_pulse,
    input encoder_step_pulse,
    output battery_present,
    output low_battery,
    output charging,
    output dc_power,
    output [7:0] soc_percent,
    output buzzer,
    output battery_low_led_n,
    output charge_led_n
);
    localparam integer CHARGE_HALF_PERIOD =
        CHARGE_HALF_PERIOD_CYCLES < 1 ? 1 : CHARGE_HALF_PERIOD_CYCLES;
    localparam integer LOW_ALARM_TIME = LOW_ALARM_CYCLES < 1 ? 1 : LOW_ALARM_CYCLES;
    localparam integer ENCODER_CLICK_TIME =
        ENCODER_CLICK_CYCLES < 1 ? 1 : ENCODER_CLICK_CYCLES;

    wire low_request;
    reg low_request_d;
    reg charge_phase;
    reg [31:0] charge_timer;
    reg [31:0] alarm_timer;
    reg [31:0] click_timer;

    // MAX17048 VCELL is 78.125 uV/LSB. Reject floating/invalid readings.
    assign battery_present = gauge_valid && (vcell >= 16'd25600) && (vcell <= 16'd57600);
    assign soc_percent = soc[15:8] > 8'd100 ? 8'd100 : soc[15:8];
    assign low_request = battery_present &&
                         (!bat_alert_n || (soc_percent <= LOW_SOC_PERCENT));
    assign low_battery = !battery_present || low_request;
    assign charging = battery_present && !dc_present_n && !chg_stat_n;
    assign dc_power = !dc_present_n && pwr_good;
    assign battery_low_led_n = !low_battery;
    assign charge_led_n = !(charging && charge_phase);
    assign buzzer = (alarm_timer != 0) || (click_timer != 0);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            low_request_d <= 1'b0;
            charge_phase <= 1'b1;
            charge_timer <= 0;
            alarm_timer <= 0;
            click_timer <= 0;
        end else begin
            low_request_d <= low_request;

            if (charging) begin
                if (charge_timer >= CHARGE_HALF_PERIOD - 1) begin
                    charge_timer <= 0;
                    charge_phase <= ~charge_phase;
                end else begin
                    charge_timer <= charge_timer + 1'b1;
                end
            end else begin
                charge_timer <= 0;
                charge_phase <= 1'b1;
            end

            if (encoder_ack_pulse) begin
                alarm_timer <= 0;
                click_timer <= 0;
            end else begin
                if (!battery_present)
                    alarm_timer <= 0;
                else if (low_request && !low_request_d)
                    alarm_timer <= LOW_ALARM_TIME;
                else if (alarm_timer != 0)
                    alarm_timer <= alarm_timer - 1'b1;

                if (encoder_step_pulse)
                    click_timer <= ENCODER_CLICK_TIME;
                else if (click_timer != 0)
                    click_timer <= click_timer - 1'b1;
            end
        end
    end
endmodule
