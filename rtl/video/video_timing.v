// Mode 2: CTA 1280x720p60; mode 1: CTA 1920x1080p30;
// Mode 3: CTA 1920x1080p24, 2750x1125 at 74.25 MHz.
// Mode 0: VESA 800x600p60.317. All use positive H/V sync.
module video_timing #(parameter VIDEO_MODE=1)(input clk,rst_n,
 output reg [11:0] x,output reg [10:0] y,
 output de,hs,vs,output frame_blank);
 localparam FHD=VIDEO_MODE==1||VIDEO_MODE==3;
 localparam HA=VIDEO_MODE==2?1280:FHD?1920:800,
  HF=VIDEO_MODE==2?110:VIDEO_MODE==3?638:FHD?88:40,
  HS=VIDEO_MODE==2?40:FHD?44:128,
  HT=VIDEO_MODE==2?1650:VIDEO_MODE==3?2750:FHD?2200:1056,
  VA=VIDEO_MODE==2?720:FHD?1080:600,
  VF=VIDEO_MODE==2?5:FHD?4:1,
  VS=VIDEO_MODE==0?4:5, VT=VIDEO_MODE==2?750:FHD?1125:628;
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin x<=0;y<=0;end
  else if(x==HT-1)begin x<=0;if(y==VT-1)y<=0;else y<=y+1'b1;end
  else x<=x+1'b1;
 assign de=(x<HA)&&(y<VA);
 assign hs=(x>=HA+HF)&&(x<HA+HF+HS);
 assign vs=(y>=VA+VF)&&(y<VA+VF+VS);
 assign frame_blank=(x==0)&&(y==VA);
endmodule
