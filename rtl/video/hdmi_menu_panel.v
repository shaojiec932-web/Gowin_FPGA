// 720p settings screen. Three pixel stages match acoustic_dashboard_zh.
module hdmi_menu_panel(
    input [10:0] x,input [9:0] y,input de,
    input [127:0] status,input [15:0] menu,
    input pixel_clk,rst_n,
    output cover,output [23:0] rgb
);
    `include "rtl/video/menu_labels.vh"
    reg [15:0] font[0:MENU_FONT_ROWS-1];
    reg [7:0] labels[0:4095];
    initial begin
        $readmemh("data/menu_font16.hex",font);
        $readmemh("data/menu_labels.hex",labels);
    end
    wire opened=menu[0];
    wire [2:0] page=menu[3:1];
    wire [3:0] cursor=menu[7:4];
    wire main_gain_status=!opened&&x>=352&&x<640&&y>=32&&y<48;
    wire [3:0] nav_selected=page==0?cursor:page-1'b1;
    wire [1:0] current_filter=status[88]?0:status[91:90]+1'b1;
    reg [23:0] background,ink;
    reg [5:0] label_id,column;
    reg [3:0] font_row,font_bit;
    reg text_on,force_character;
    reg [7:0] forced_character;
    integer i,origin_y;
    reg [5:0] item_label;
    reg active_item;

    function [5:0] filter_label;
        input [1:0] mode;
        begin case(mode)
            0:filter_label=M_BYPASS;
            1:filter_label=M_LOW;
            2:filter_label=M_HIGH;
            default:filter_label=M_BAND;
        endcase end
    endfunction

    // Drawing and text coordinates contain no division by variable operands.
    always @*begin
        background=24'h091421;ink=24'hdbe8f4;
        label_id=M_TITLE;column=0;font_row=0;font_bit=0;
        text_on=0;force_character=0;forced_character=0;
        origin_y=0;item_label=M_SOURCE;active_item=0;
        if(y<96||y>=656)background=24'h122638;
        if(y==95||y==656)background=24'h2a4155;
        if(x>=48&&x<448&&y>=120&&y<624)background=24'h102131;
        if(x>=472&&x<1232&&y>=120&&y<624)background=24'h102131;
        if(((x==48||x==447)&&y>=120&&y<624)||((y==120||y==623)&&x>=48&&x<448))background=24'h294154;
        if(((x==472||x==1231)&&y>=120&&y<624)||((y==120||y==623)&&x>=472&&x<1232))background=24'h294154;
        if(x>=1072&&x<1232&&y>=28&&y<68)background=24'h183f51;

        if(x>=48&&x<304&&y>=28&&y<60)begin
            text_on=1;label_id=M_TITLE;column=(x-48)>>5;
            font_row=(y-28)>>1;font_bit=(x-48)>>1;ink=24'hffffff;
        end
        if(x>=336&&x<912&&y>=40&&y<56)begin
            text_on=1;label_id=M_HEADER;column=(x-336)>>4;
            font_row=y-40;font_bit=x-336;ink=24'h8aa6be;
        end
        if(x>=1080&&x<1232&&y>=40&&y<56)begin
            text_on=1;label_id=M_CONFIRM;column=(x-1080)>>4;
            font_row=y-40;font_bit=x-1080;ink=24'h62dfcc;
        end

        for(i=0;i<8;i=i+1)begin
            origin_y=136+i*56;
            if(nav_selected==i&&x>=64&&x<432&&y>=origin_y&&y<origin_y+56)background=24'h1b3e53;
            if(nav_selected==i&&x>=64&&x<68&&y>=origin_y&&y<origin_y+56)background=24'h62dfcc;
            if(x>=80&&x<96&&y>=origin_y+12&&y<origin_y+28)begin
                text_on=1;force_character=1;forced_character=MENU_DIGIT_BASE+i+1;
                font_row=y-origin_y-12;font_bit=x-80;ink=24'h62dfcc;
            end
            if(x>=112&&x<416&&y>=origin_y+12&&y<origin_y+28)begin
                text_on=1;force_character=0;
                case(i)
                    0:label_id=M_SOURCE;
                    1:label_id=M_FILTER;
                    2:label_id=M_VOLUME;
                    3:label_id=M_MUTE;
                    4:label_id=M_SYSTEM;
                    5:label_id=M_OUTPUT_TEST;
                    6:label_id=M_NOISE;
                    default:label_id=M_EXIT;
                endcase
                column=(x-112)>>4;font_row=y-origin_y-12;font_bit=x-112;
                ink=nav_selected==i?24'hffffff:24'hdbe8f4;
            end
            if(x>=112&&x<432&&y>=origin_y+32&&y<origin_y+48)begin
                text_on=1;force_character=0;
                case(i)
                    0:label_id=M_SOURCE_DESC;
                    1:label_id=M_FILTER_DESC;
                    2:label_id=M_VOLUME_DESC;
                    3:label_id=M_MUTE_DESC;
                    4:label_id=M_SYSTEM_DESC;
                    5:label_id=M_OUTPUT_TEST_DESC;
                    6:label_id=M_NOISE_DESC;
                    default:label_id=M_EXIT_DESC;
                endcase
                column=(x-112)>>4;font_row=y-origin_y-32;font_bit=x-112;ink=24'h8aa6be;
            end
        end

        if(x>=504&&x<1200&&y>=144&&y<160)begin
            text_on=1;force_character=0;
            case(page)
                0:label_id=M_CURRENT;
                1:label_id=M_SOURCE;
                2:label_id=M_FILTER;
                3:label_id=M_VOLUME;
                4:label_id=M_MUTE;
                6:label_id=M_OUTPUT_TEST;
                7:label_id=M_NOISE;
                default:label_id=M_SYSTEM;
            endcase
            column=(x-504)>>4;font_row=y-144;font_bit=x-504;ink=24'h62dfcc;
        end
        if(page==7&&x>=504&&x<1200&&y>=166&&y<182)begin
            text_on=1;force_character=0;label_id=menu[15]?M_MIC:M_LINE;
            column=(x-504)>>4;font_row=y-166;font_bit=x-504;ink=24'h8aa6be;
        end
        if(x>=504&&x<1200&&y==184)background=24'h294154;

        if(page==0)begin
            for(i=0;i<4;i=i+1)begin
                origin_y=216+i*64;
                if(x>=520&&x<1184&&y>=origin_y&&y<origin_y+16)begin
                    text_on=1;force_character=0;
                    case(i)
                        0:label_id=status[80]?M_MIC:M_LINE;
                        1:label_id=filter_label(current_filter);
                        2:label_id=M_VOLUME_VALUE;
                        default:label_id=status[89]?M_MUTED:M_ENABLED;
                    endcase
                    column=(x-520)>>4;font_row=y-origin_y;font_bit=x-520;ink=24'hffffff;
                end
            end
            if(x>=520&&x<1184&&y>=528&&y<544)begin
                text_on=1;label_id=M_APPLIED;column=(x-520)>>4;
                font_row=y-528;font_bit=x-520;ink=24'h8aa6be;
            end
        end else if(page==1||page==2||page==4||page==6||page==7)begin
            for(i=0;i<5;i=i+1)begin
                origin_y=208+i*64;item_label=M_BACK;active_item=0;
                if(page==1)begin
                    if(i==0)item_label=M_LINE;
                    if(i==1)item_label=M_MIC;
                    active_item=i<2&&status[80]==i;
                end else if(page==2)begin
                    if(i<4)item_label=filter_label(i);
                    active_item=i<4&&current_filter==i;
                end else if(page==4)begin
                    if(i==0)item_label=M_ENABLED;
                    if(i==1)item_label=M_MUTED;
                    active_item=i<2&&status[89]==i;
                end else if(page==7)begin
                    case(i)
                        0:item_label=M_NOISE_OFF;
                        1:item_label=M_NOISE_LIGHT;
                        2:item_label=M_NOISE_MED;
                        3:item_label=M_NOISE_STRONG;
                        default:item_label=M_BACK;
                    endcase
                    active_item=i<4&&menu[14:13]==i;
                end else begin
                    if(i==0)item_label=M_TEST_OFF;
                    if(i==1)item_label=M_TEST_ON;
                    active_item=i<2&&menu[12]==i;
                end
                if(page==2||page==7||i<3)begin
                    if(x>=504&&x<1200&&y>=origin_y&&y<origin_y+48)begin
                        if(cursor==i)background=24'h1b3e53;
                        if(cursor==i&&x<508)background=24'h62dfcc;
                    end
                    if(x>=528&&x<1040&&y>=origin_y+16&&y<origin_y+32)begin
                        text_on=1;force_character=0;label_id=item_label;column=(x-528)>>4;
                        font_row=y-origin_y-16;font_bit=x-528;ink=cursor==i?24'hffffff:24'hb7ccdd;
                    end
                    if(active_item&&x>=1088&&x<1184&&y>=origin_y+16&&y<origin_y+32)begin
                        text_on=1;force_character=0;label_id=M_CURRENT;column=(x-1088)>>4;
                        font_row=y-origin_y-16;font_bit=x-1088;ink=24'hf2be65;
                    end
                end
            end
        end else if(page==3)begin
            if(x>=528&&x<912&&y>=224&&y<256)begin
                text_on=1;label_id=M_VOLUME_VALUE;column=(x-528)>>5;
                font_row=(y-224)>>1;font_bit=(x-528)>>1;ink=24'hffffff;
            end
            if(x>=528&&x<1008&&y>=280&&y<296)begin
                text_on=1;label_id=M_VOLUME_DB;column=(x-528)>>4;
                font_row=y-280;font_bit=x-528;ink=24'h8aa6be;
            end
            for(i=0;i<8;i=i+1)begin
                if(x>=520+i*80&&x<592+i*80&&y>=336&&y<400)background=cursor==i?24'h255b67:24'h1a3044;
                if(x>=544+i*80&&x<560+i*80&&y>=360&&y<376)begin
                    text_on=1;force_character=1;forced_character=MENU_DIGIT_BASE+i;
                    font_row=y-360;font_bit=x-544-i*80;ink=24'hffffff;
                end
            end
            if(x>=528&&x<1184&&y>=456&&y<472)begin
                text_on=1;label_id=M_VOLUME_APPLY;column=(x-528)>>4;
                font_row=y-456;font_bit=x-528;ink=24'h62dfcc;
            end
        end else begin
            for(i=0;i<6;i=i+1)begin
                origin_y=208+i*56;
                if(x>=528&&x<1184&&y>=origin_y&&y<origin_y+16)begin
                    text_on=1;force_character=0;
                    case(i)
                        0:label_id=status[87]?M_SOC:M_NO_BATTERY;
                        1:label_id=status[86]?M_CHARGING:M_NOT_CHARGING;
                        2:label_id=status[85]?M_DC_ON:M_DC_OFF;
                        3:label_id=status[95]&&status[82]?M_CLOCK_ON:M_CLOCK_OFF;
                        4:label_id=status[111]?M_UART_ON:M_UART_OFF;
                        default:label_id=M_NETWORK_NOTE;
                    endcase
                    column=(x-528)>>4;font_row=y-origin_y;font_bit=x-528;ink=24'hdbe8f4;
                end
            end
        end

        if(((page>=1&&page<=4)||page==6)&&x>=504&&x<1200&&y>=584&&y<600)begin
            text_on=1;force_character=0;
            case(page)
                1:label_id=M_SOURCE_NOTE;
                2:label_id=M_FILTER_NOTE;
                3:label_id=M_VOLUME_NOTE;
                6:label_id=M_TEST_NOTE;
                default:label_id=M_MUTE_NOTE;
            endcase
            column=(x-504)>>4;font_row=y-584;font_bit=x-504;ink=24'h8aa6be;
        end
        if(x>=48&&x<752&&y>=680&&y<696)begin
            text_on=1;force_character=0;
            label_id=page==0?M_ROOT_HINT:page==5?M_STATUS_HINT:M_EDIT_HINT;
            column=(x-48)>>4;font_row=y-680;font_bit=x-48;ink=24'h62dfcc;
        end
        if(x>=752&&x<1232&&y>=680&&y<696)begin
            text_on=1;force_character=0;label_id=M_FOOT;column=(x-752)>>4;
            font_row=y-680;font_bit=x-752;ink=24'hb7ccdd;
        end
        if(!opened&&main_gain_status)begin
            background=menu[11]?24'h24434a:24'h202824;
            text_on=1;force_character=0;
            if(x<496)begin label_id=M_WAVE_GAIN_VALUE;column=(x-352)>>4;font_bit=x-352;end
            else begin
                label_id=menu[11]?M_WAVE_GAIN_EDIT:menu[12]?M_TEST_ACTIVE:M_WAVE_GAIN_IDLE;
                column=(x-512)>>4;font_bit=x-512;
            end
            font_row=y-32;ink=menu[11]?24'h63d8bd:24'hb7c5bd;
        end
    end

    reg [11:0] lookup_address;
    reg [3:0] lookup_row,lookup_bit;
    reg [23:0] lookup_background,lookup_ink;
    reg lookup_de,lookup_text,lookup_cover,lookup_force;
    reg [7:0] lookup_character;
    reg [127:0] lookup_status;
    reg [15:0] lookup_menu;
    reg [7:0] selected_character;
    reg [3:0] selected_row,selected_bit;
    reg [23:0] selected_background,selected_ink;
    reg selected_de,selected_text,selected_cover;
    reg [15:0] glyph_row;
    reg [23:0] stage_background,stage_ink;
    reg [3:0] stage_bit;
    reg stage_de,stage_text,stage_cover;

    function [8:0] numeric_character;
        input [11:0] address;
        input [127:0] st;
        input [15:0] mn;
        reg [7:0] digit,value;
        reg override_digit;
        begin
            override_digit=0;digit=0;value=0;
            if(address[11:6]==M_VOLUME_VALUE&&address[5:0]==3)begin
                digit=MENU_DIGIT_BASE+(mn[3:1]==3?mn[7:4]:{1'b0,st[94:92]});override_digit=1;
            end
            if(address[11:6]==M_VOLUME_DB&&(address[5:0]==3||address[5:0]==4))begin
                value=mn[7:4]*6;
                digit=MENU_DIGIT_BASE+(address[5:0]==3?value/10:value%10);override_digit=1;
            end
            if(address[11:6]==M_SOC&&address[5:0]>=3&&address[5:0]<=5)begin
                value=st[79:72]>100?100:st[79:72];override_digit=1;
                case(address[5:0])
                    3:digit=MENU_DIGIT_BASE+value/100;
                    4:digit=MENU_DIGIT_BASE+(value/10)%10;
                    default:digit=MENU_DIGIT_BASE+value%10;
                endcase
            end
            if(address[11:6]==M_WAVE_GAIN_VALUE&&address[5:0]>=6&&address[5:0]<=8)begin
                value=8'd1<<mn[10:8];override_digit=1;
                case(address[5:0])
                    6:digit=MENU_DIGIT_BASE+value/100;
                    7:digit=MENU_DIGIT_BASE+(value/10)%10;
                    default:digit=MENU_DIGIT_BASE+value%10;
                endcase
            end
            numeric_character={override_digit,digit};
        end
    endfunction
    wire [8:0] numeric_digit=numeric_character(lookup_address,lookup_status,lookup_menu);
    always @(posedge pixel_clk)glyph_row<=font[{selected_character,selected_row}];
    always @(posedge pixel_clk or negedge rst_n)
        if(!rst_n)begin
            lookup_address<=0;lookup_row<=0;lookup_bit<=0;lookup_background<=0;lookup_ink<=0;
            lookup_de<=0;lookup_text<=0;lookup_cover<=0;lookup_force<=0;lookup_character<=0;lookup_status<=0;lookup_menu<=0;
            selected_character<=0;selected_row<=0;selected_bit<=0;selected_background<=0;selected_ink<=0;
            selected_de<=0;selected_text<=0;selected_cover<=0;
            stage_background<=0;stage_ink<=0;stage_bit<=0;stage_de<=0;stage_text<=0;stage_cover<=0;
        end else begin
            lookup_address<={label_id,column};lookup_row<=font_row;lookup_bit<=font_bit;
            lookup_background<=background;lookup_ink<=ink;lookup_de<=de;lookup_text<=text_on;lookup_cover<=opened||main_gain_status;
            lookup_force<=force_character;lookup_character<=forced_character;lookup_status<=status;lookup_menu<=menu;
            selected_character<=lookup_force?lookup_character:numeric_digit[8]?numeric_digit[7:0]:labels[lookup_address];
            selected_row<=lookup_row;selected_bit<=lookup_bit;selected_background<=lookup_background;selected_ink<=lookup_ink;
            selected_de<=lookup_de;selected_text<=lookup_text;selected_cover<=lookup_cover;
            stage_background<=selected_background;stage_ink<=selected_ink;stage_bit<=selected_bit;
            stage_de<=selected_de;stage_text<=selected_text;stage_cover<=selected_cover;
        end
    assign cover=stage_cover;
    assign rgb=!stage_de?24'd0:stage_text&&glyph_row[15-stage_bit]?stage_ink:stage_background;
endmodule
