// Local UI controls. Menu navigation never depends on ADC sample contents.
// Audio changes commit together at the next sample boundary.
module board_audio_menu_control #(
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
    output reg [3:0] menu_cursor
);
    wire mode_press,line_press,key_press,confirm_press;
    button_pulse #(.DEBOUNCE_CYCLES(DEBOUNCE_CYCLES)) mb(clk,rst_n,mode_n,mode_press);
    button_pulse #(.DEBOUNCE_CYCLES(DEBOUNCE_CYCLES)) lb(clk,rst_n,line_n,line_press);
    button_pulse #(.DEBOUNCE_CYCLES(DEBOUNCE_CYCLES)) kb(clk,rst_n,enc_key_n,key_press);
    button_pulse #(.DEBOUNCE_CYCLES(DEBOUNCE_CYCLES)) cb(clk,rst_n,confirm_n,confirm_press);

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
    reg [31:0] click_timer;
    reg [3:0] root_cursor;
    reg [3:0] cursor_max;
    always @*begin
        case(menu_page)
            0:cursor_max=5;
            1:cursor_max=2;
            2:cursor_max=4;
            3:cursor_max=7;
            4:cursor_max=2;
            default:cursor_max=0;
        endcase
    end

    always @(posedge clk or negedge rst_n)
        if(!rst_n)begin
            bypass<=1;mic<=0;mute<=0;preset<=0;attenuation<=0;config_seq<=0;
            encoder_step_pulse<=0;quarter_steps<=0;
            shadow_mode<=0;shadow_mic<=0;shadow_mute<=0;shadow_att<=0;pending<=0;
            click_wait<=0;click_timer<=0;menu_open<=0;menu_page<=0;menu_cursor<=0;root_cursor<=0;
        end else begin
            encoder_step_pulse<=0;
            if(sample_tick&&pending)begin
                bypass<=shadow_mode==0;
                preset<=shadow_mode==0?0:shadow_mode-1'b1;
                mic<=shadow_mic;mute<=shadow_mute;attenuation<=shadow_att;
                config_seq<=config_seq+1'b1;pending<=0;
            end

            // Wait for the second press before interpreting a single press.
            // A menu double click must never produce a transient mute change.
            if(key_press)begin
                if(click_wait)begin
                    click_wait<=0;click_timer<=0;
                    menu_open<=!menu_open;menu_page<=0;menu_cursor<=0;root_cursor<=0;
                end else begin click_wait<=1;click_timer<=0;end
            end else if(click_wait)begin
                if(click_timer>=DOUBLE_CLICK_CYCLES-1)begin
                    click_wait<=0;click_timer<=0;
                    if(!menu_open)begin shadow_mute<=!shadow_mute;pending<=1;end
                end else click_timer<=click_timer+1'b1;
            end

            if(!menu_open)begin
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
                    end else if(detent_up&&shadow_att<7)begin shadow_att<=shadow_att+1'b1;pending<=1;end
                    else if(detent_down&&shadow_att>0)begin shadow_att<=shadow_att-1'b1;pending<=1;end
                end else quarter_steps<=quarter_steps+{{2{delta[1]}},delta};
            end

            if(confirm_press&&menu_open)begin
                click_wait<=0;click_timer<=0;
                if(menu_page==0)begin
                    root_cursor<=menu_cursor;
                    case(menu_cursor)
                        0:begin menu_page<=1;menu_cursor<={3'b000,shadow_mic};end
                        1:begin menu_page<=2;menu_cursor<={2'b00,shadow_mode};end
                        2:begin menu_page<=3;menu_cursor<={1'b0,shadow_att};end
                        3:begin menu_page<=4;menu_cursor<={3'b000,shadow_mute};end
                        4:begin menu_page<=5;menu_cursor<=0;end
                        default:begin menu_open<=0;menu_page<=0;menu_cursor<=0;end
                    endcase
                end else begin
                    case(menu_page)
                        1:if(menu_cursor<2)begin shadow_mic<=menu_cursor[0];pending<=1;end
                        2:if(menu_cursor<4)begin shadow_mode<=menu_cursor[1:0];pending<=1;end
                        3:begin shadow_att<=menu_cursor[2:0];pending<=1;end
                        4:if(menu_cursor<2)begin shadow_mute<=menu_cursor[0];pending<=1;end
                        default:begin end
                    endcase
                    menu_page<=0;menu_cursor<=root_cursor;
                end
            end
        end
endmodule
