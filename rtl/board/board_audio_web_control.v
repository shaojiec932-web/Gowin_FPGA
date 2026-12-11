// Local menu and transactional UDP controls. Menu navigation never depends on ADC sample contents.
// Audio changes commit together at the next sample boundary.
module board_audio_web_control #(
    parameter integer CLK_HZ=50000000,
    parameter integer DEBOUNCE_CYCLES=1000000,
    parameter integer DOUBLE_CLICK_CYCLES=(CLK_HZ/1000)*350
)(
    input clk,rst_n,sample_tick,
    input mode_n,line_n,enc_key_n,enc_a,enc_b,confirm_n,
    output reg bypass,mic,mute,
    output reg [1:0] preset,
    output reg [2:0] attenuation,
    output reg [31:0] config_seq,
    output reg encoder_step_pulse,
    output reg menu_open,
    output reg [2:0] menu_page,
    output reg [3:0] menu_cursor,
    input command_valid,input [7:0] command_addr,
    input [31:0] command_value,command_seq,
    output reg [31:0] received_seq,applied_seq,
    output reg [7:0] config_error,
    output reg stream_enable,test_tone,
    output reg [15:0] enter_level,exit_level,
    output reg [7:0] min_frames,cooldown,
    output reg wave_gain_edit,
    output reg [2:0] wave_gain,
    output reg [1:0] noise_level,mic_noise_level,
    output reg noise_edit_mic,
    output reg wave_period_edit,
    output reg [2:0] wave_period,
    input wave_hold_n,
    output reg wave_hold,
    output reg [15:0] spectrum_min_hz,spectrum_max_hz
);
    wire mode_press,line_press,key_press,confirm_press,wave_hold_press;
    button_pulse #(.DEBOUNCE_CYCLES(DEBOUNCE_CYCLES)) mb(clk,rst_n,mode_n,mode_press);
    button_pulse #(.DEBOUNCE_CYCLES(DEBOUNCE_CYCLES)) lb(clk,rst_n,line_n,line_press);
    button_pulse #(.DEBOUNCE_CYCLES(DEBOUNCE_CYCLES)) kb(clk,rst_n,enc_key_n,key_press);
    button_pulse #(.DEBOUNCE_CYCLES(DEBOUNCE_CYCLES)) cb(clk,rst_n,confirm_n,confirm_press);
    button_pulse #(.DEBOUNCE_CYCLES(DEBOUNCE_CYCLES)) hb(clk,rst_n,wave_hold_n,wave_hold_press);

    (* ASYNC_REG="TRUE" *) reg [1:0] enc1,enc2;
    reg [1:0] enc_stable;
    reg [15:0] enc_count;
    localparam ENC_STABLE_CYCLES=DEBOUNCE_CYCLES<50?2:DEBOUNCE_CYCLES/20;
    always @(posedge clk or negedge rst_n)
        if(!rst_n)begin enc1<=3;enc2<=3;enc_stable<=3;enc_count<=0;end
        else begin
            enc1<={enc_a,enc_b};enc2<=enc1;
            if(enc2==enc_stable)enc_count<=0;
            else if(enc_count>=ENC_STABLE_CYCLES-1)begin enc_stable<=enc2;enc_count<=0;end
            else enc_count<=enc_count+1'b1;
        end
    wire signed [1:0] delta;
    quadrature_encoder encoder(clk,rst_n,enc_stable[1],enc_stable[0],delta);
    reg signed [3:0] quarter_steps;
    wire detent_up=delta>0&&quarter_steps==3;
    wire detent_down=delta<0&&quarter_steps==-3;

    reg [1:0] shadow_mode;
    reg shadow_mic,shadow_mute,pending,click_wait;
    reg [2:0] shadow_att;
    reg [1:0] shadow_noise,shadow_mic_noise;
    reg [31:0] click_timer;
    reg confirm_wait;
    reg [31:0] confirm_timer;
    reg [31:0] net_shadow[0:9];
    reg [15:0] shadow_spectrum_min,shadow_spectrum_max;
    reg net_dirty,remote_pending;
    reg [31:0] net_base_version,pending_seq;
    reg shadow_stream,shadow_tone;
    reg [15:0] shadow_enter,shadow_exit;
    reg [7:0] shadow_min,shadow_cool;
    wire local_change = (!menu_open&&(mode_press||line_press)) ||
        (!menu_open&&click_wait&&!key_press&&click_timer>=DOUBLE_CLICK_CYCLES-1) ||
        (!menu_open&&!wave_gain_edit&&!wave_period_edit&&(detent_up||detent_down)) ||
        (confirm_press&&menu_open&&((menu_page>=1&&menu_page<=4)||menu_page==6||menu_page==7));
    wire [31:0] live_flags={25'd0,shadow_noise,shadow_tone,shadow_stream,shadow_mic,shadow_mute,shadow_mode==0};
    integer net_i;
    reg [3:0] root_cursor;
    reg [3:0] cursor_max;
    always @*begin
        case(menu_page)
            0:cursor_max=7;
            1:cursor_max=2;
            2:cursor_max=4;
            3:cursor_max=7;
            4:cursor_max=2;
            6:cursor_max=2;
            7:cursor_max=4;
            default:cursor_max=0;
        endcase
    end

    always @(posedge clk or negedge rst_n)
        if(!rst_n)begin
            bypass<=1;mic<=0;mute<=0;preset<=0;attenuation<=0;config_seq<=0;
            received_seq<=0;applied_seq<=0;config_error<=0;
            stream_enable<=1;test_tone<=0;enter_level<=12000;exit_level<=8000;min_frames<=2;cooldown<=10;
            shadow_stream<=1;shadow_tone<=0;shadow_enter<=12000;shadow_exit<=8000;shadow_min<=2;shadow_cool<=10;
            spectrum_min_hz<=20;spectrum_max_hz<=20000;shadow_spectrum_min<=20;shadow_spectrum_max<=20000;
            net_dirty<=0;remote_pending<=0;net_base_version<=0;pending_seq<=0;
            for(net_i=0;net_i<10;net_i=net_i+1)net_shadow[net_i]<=0;
            encoder_step_pulse<=0;quarter_steps<=0;
            wave_gain_edit<=0;wave_gain<=0;noise_level<=2;shadow_noise<=2;mic_noise_level<=1;shadow_mic_noise<=1;noise_edit_mic<=0;
            wave_period_edit<=0;wave_period<=0;wave_hold<=0;confirm_wait<=0;confirm_timer<=0;
            shadow_mode<=0;shadow_mic<=0;shadow_mute<=0;shadow_att<=0;pending<=0;
            click_wait<=0;click_timer<=0;menu_open<=0;menu_page<=0;menu_cursor<=0;root_cursor<=0;
        end else begin
            encoder_step_pulse<=0;
            if(sample_tick&&pending)begin
                bypass<=shadow_mode==0;
                preset<=shadow_mode==0?0:shadow_mode-1'b1;
                mic<=shadow_mic;mute<=shadow_mute;attenuation<=shadow_att;
                stream_enable<=shadow_stream;test_tone<=shadow_tone;noise_level<=shadow_noise;mic_noise_level<=shadow_mic_noise;
                enter_level<=shadow_enter;exit_level<=shadow_exit;min_frames<=shadow_min;cooldown<=shadow_cool;
                spectrum_min_hz<=shadow_spectrum_min;spectrum_max_hz<=shadow_spectrum_max;
                config_seq<=config_seq+1'b1;pending<=0;
                if(remote_pending)begin applied_seq<=pending_seq;remote_pending<=0;end
            end

            // Wait for the second press before interpreting a single press.
            // A menu double click must never produce a transient mute change.
            if(key_press)begin
                if(click_wait)begin
                    click_wait<=0;click_timer<=0;
                    menu_open<=!menu_open;menu_page<=0;menu_cursor<=0;root_cursor<=0;
                    wave_gain_edit<=0;quarter_steps<=0;
                end else begin click_wait<=1;click_timer<=0;end
            end else if(click_wait)begin
                if(click_timer>=DOUBLE_CLICK_CYCLES-1)begin
                    click_wait<=0;click_timer<=0;
                    if(!menu_open&&!remote_pending)begin shadow_mute<=!shadow_mute;pending<=1;end
                end else click_timer<=click_timer+1'b1;
            end

            if(!menu_open&&!remote_pending)begin
                if(mode_press)begin shadow_mode<=shadow_mode+1'b1;pending<=1;end
                if(line_press)begin shadow_mic<=!shadow_mic;pending<=1;end
            end

            if(delta!=0)begin
                if(detent_up||detent_down)begin
                    quarter_steps<=0;encoder_step_pulse<=1;
                    if(menu_open)begin
                        if(menu_page==3)begin
                            if(detent_up&&menu_cursor<7)menu_cursor<=menu_cursor+1'b1;
                            else if(detent_down&&menu_cursor>0)menu_cursor<=menu_cursor-1'b1;
                        end else if(detent_up)menu_cursor<=menu_cursor>=cursor_max?0:menu_cursor+1'b1;
                        else menu_cursor<=menu_cursor==0?cursor_max:menu_cursor-1'b1;
                    end else if(wave_hold||wave_period_edit)begin
                        if(detent_up&&wave_period<7)wave_period<=wave_period+1'b1;
                        else if(detent_down&&wave_period>0)wave_period<=wave_period-1'b1;
                    end else if(wave_gain_edit)begin
                        if(detent_up&&wave_gain<7)wave_gain<=wave_gain+1'b1;
                        else if(detent_down&&wave_gain>0)wave_gain<=wave_gain-1'b1;
                    end else if(!remote_pending&&detent_up&&shadow_att<7)begin shadow_att<=shadow_att+1'b1;pending<=1;end
                    else if(!remote_pending&&detent_down&&shadow_att>0)begin shadow_att<=shadow_att-1'b1;pending<=1;end
                end else quarter_steps<=quarter_steps+{{2{delta[1]}},delta};
            end

            if(wave_hold_press&&!menu_open)begin
                wave_hold<=!wave_hold;
                wave_period_edit<=!wave_hold;
                wave_gain_edit<=0;
                quarter_steps<=0;
            end

            // On the dashboard a single T11 press edits display gain; a double
            // press enters or exits the waveform time-base selector.
            if(confirm_press&&!menu_open)begin
                if(confirm_wait)begin
                    confirm_wait<=0;confirm_timer<=0;
                    wave_period_edit<=!wave_period_edit;
                    wave_gain_edit<=0;quarter_steps<=0;
                end else begin confirm_wait<=1;confirm_timer<=0;end
            end else if(confirm_wait)begin
                if(confirm_timer>=DOUBLE_CLICK_CYCLES-1)begin
                    confirm_wait<=0;confirm_timer<=0;
                    wave_gain_edit<=!wave_gain_edit;quarter_steps<=0;
                end else confirm_timer<=confirm_timer+1'b1;
            end

            if(confirm_press&&menu_open&&!remote_pending)begin
                confirm_wait<=0;confirm_timer<=0;
                click_wait<=0;click_timer<=0;
                if(menu_page==0)begin
                    root_cursor<=menu_cursor;
                    case(menu_cursor)
                        0:begin menu_page<=1;menu_cursor<={3'b000,shadow_mic};end
                        1:begin menu_page<=2;menu_cursor<={2'b00,shadow_mode};end
                        2:begin menu_page<=3;menu_cursor<={1'b0,shadow_att};end
                        3:begin menu_page<=4;menu_cursor<={3'b000,shadow_mute};end
                        4:begin menu_page<=5;menu_cursor<=0;end
                        5:begin menu_page<=6;menu_cursor<={3'd0,shadow_tone};end
                        6:begin menu_page<=7;menu_cursor<={2'd0,shadow_mic?shadow_mic_noise:shadow_noise};noise_edit_mic<=shadow_mic;end
                        default:begin menu_open<=0;menu_page<=0;menu_cursor<=0;end
                    endcase
                end else begin
                    case(menu_page)
                        1:if(menu_cursor<2)begin shadow_mic<=menu_cursor[0];pending<=1;end
                        2:if(menu_cursor<4)begin shadow_mode<=menu_cursor[1:0];pending<=1;end
                        3:begin shadow_att<=menu_cursor[2:0];pending<=1;end
                        4:if(menu_cursor<2)begin shadow_mute<=menu_cursor[0];pending<=1;end
                        6:if(menu_cursor<2)begin
                            shadow_tone<=menu_cursor[0];pending<=1;
                            // A local DAC check starts at a moderate level and
                            // bypasses filters so a known sine reaches Line-Out.
                            if(menu_cursor==1)begin shadow_mode<=0;shadow_mute<=0;shadow_att<=2;end
                        end
                        7:if(menu_cursor<4)begin
                            if(noise_edit_mic)shadow_mic_noise<=menu_cursor[1:0];else shadow_noise<=menu_cursor[1:0];
                            pending<=1;end
                        default:begin end
                    endcase
                    menu_page<=0;menu_cursor<=root_cursor;
                end
            end
            // Local operation takes priority over an overlapping remote commit.
            // A remote batch is separate from local shadows: a partially written
            // batch never leaks into a local button change.
            if(local_change)begin
                net_dirty<=0;
                // An accepted remote batch owns the shadows until its sample
                // boundary; the local write guards above prevent a mixed batch.
            end
            if(command_valid)begin
                received_seq<=command_seq;
                if(pending||local_change)config_error<=3;
                else if(command_addr<=9)begin
                    if((command_addr==0&&command_value<=127)||
                       (command_addr==1&&command_value<=2)||
                       (command_addr==2&&command_value<=7)||
                       ((command_addr==3||command_addr==4)&&command_value<=32768)||
                       (command_addr==5&&command_value>=1&&command_value<=255)||
                       (command_addr==6&&command_value<=255)||
                       (command_addr==7&&command_value<=3)||
                       ((command_addr==8||command_addr==9)&&command_value>=20&&command_value<=20000))begin
                        if(!net_dirty)begin
                            net_shadow[0]<=live_flags;
                            net_shadow[1]<=shadow_mode==0?0:shadow_mode-1'b1;
                            net_shadow[2]<=shadow_att;net_shadow[3]<=shadow_enter;
                            net_shadow[4]<=shadow_exit;net_shadow[5]<=shadow_min;net_shadow[6]<=shadow_cool;net_shadow[7]<=shadow_mic_noise;
                            net_shadow[8]<=shadow_spectrum_min;net_shadow[9]<=shadow_spectrum_max;
                            net_base_version<=config_seq;
                        end
                        net_shadow[command_addr]<=command_value;net_dirty<=1;config_error<=0;
                    end else config_error<=1;
                end else if(command_addr==8'h7f&&command_value==32'ha55a)begin
                    if(!net_dirty||net_base_version!=config_seq)config_error<=5;
                    else if(net_shadow[3]<=net_shadow[4])config_error<=2;
                    else if(net_shadow[8]>=net_shadow[9])config_error<=2;
                    else begin
                        shadow_mode<=net_shadow[0][0]?0:net_shadow[1][1:0]+1'b1;
                        shadow_mic<=net_shadow[0][2];shadow_mute<=net_shadow[0][1];
                        shadow_stream<=net_shadow[0][3];shadow_tone<=net_shadow[0][4];shadow_noise<=net_shadow[0][6:5];shadow_mic_noise<=net_shadow[7][1:0];
                        shadow_att<=net_shadow[2][2:0];shadow_enter<=net_shadow[3][15:0];
                        shadow_exit<=net_shadow[4][15:0];shadow_min<=net_shadow[5][7:0];shadow_cool<=net_shadow[6][7:0];
                        shadow_spectrum_min<=net_shadow[8][15:0];shadow_spectrum_max<=net_shadow[9][15:0];
                        pending<=1;remote_pending<=1;pending_seq<=command_seq;net_dirty<=0;config_error<=0;
                    end
                end else config_error<=1;
            end
        end
endmodule
