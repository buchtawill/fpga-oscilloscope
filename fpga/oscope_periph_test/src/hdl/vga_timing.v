`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: WPI
// Engineer: JWB
// 
// Create Date: 01/18/2023 10:22:22 PM
// Design Name: Lab2
// Module Name: vga_timing
// Project Name: Lab2
// Target Devices: Basys3
// Tool Versions: 2022.1
// Description: Generates timing signals for a vga monitor
// 
// Dependencies: none
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////

//http://tinyvga.com/vga-timing

module vga_timing(
        input  wire        vgaClk,              //video clock (108MHz for 1280x1024)
        output wire [11:0] x, y,                //current x and y coords
        output wire        hsync, vsync, valid  //sync signals
    );
    
    reg [11:0] h_count, v_count;    //x and y value storage
    reg hsync_reg, vsync_reg;       //store hsync and vsync values
    
    //parameters are for 1280x1024, 108MHz clock
    localparam h_fs  = 1688;    //horizontal full screen
    localparam h_vis = 1280;    //horizontal visible area
    localparam h_fp  = 48;      //horizontal front porch
    localparam h_sp  = 112;     //horizontal sync pulse
    localparam h_bp  = 248;     //not used
    localparam h_pol = 1'b1;    //non-inverted logic
    
    localparam v_fs  = 1066;    //vertical full screen
    localparam v_vis = 1024;    //vertical visible area
    localparam v_fp  = 1;       //vertical front porch
    localparam v_sp  = 3;       //vertical sync pulse
    localparam v_bp  = 38;      //not used
    localparam v_pol = 1'b1;    //non-inverted logic
    
//    //parameters are for 640x480, 25.175MHz clock
//    localparam h_fs  = 800;     //horizontal full screen
//    localparam h_vis = 640;     //horizontal visible area
//    localparam h_fp  = 16;      //horizontal front porch
//    localparam h_sp  = 96;      //horizontal sync pulse
//    localparam h_bp  = 48;      //not used
//    localparam h_pol = 1'b1;    //non-inverted logic
    
//    localparam v_fs  = 525;     //vertical full screen
//    localparam v_vis = 480;     //vertical visible area
//    localparam v_fp  = 10;      //vertical front porch
//    localparam v_sp  = 2;       //vertical sync pulse
//    localparam v_bp  = 33;      //not used
//    localparam v_pol = 1'b1;    //non-inverted logic
    
    //parameters are for 1920x1080, 148.5MHz clock
//    localparam h_fs  = 2200;     //horizontal full screen
//    localparam h_vis = 1920;     //horizontal visible area
//    localparam h_fp  = 88;       //horizontal front porch
//    localparam h_sp  = 44;       //horizontal sync pulse
//    localparam h_bp  = 148;      //not used
//    localparam h_pol = 1'b1;     //non-inverted logic
    
//    localparam v_fs  = 1125;     //vertical full screen
//    localparam v_vis = 1080;     //vertical visible area
//    localparam v_fp  = 4;        //vertical front porch
//    localparam v_sp  = 5;        //vertical sync pulse
//    localparam v_bp  = 36;       //not used
//    localparam v_pol = 1'b1;     //non-inverted logic
    
    
    initial begin
        hsync_reg <= ~h_pol;    //hsync low
        vsync_reg <= ~v_pol;    //vsync low
    end
      
    //////////////////////////////////////////////////////
    //deal with counters
    always @(posedge vgaClk)begin   
        h_count <= h_count + 1;     //every clock cycle, increase x coordinate
        if(h_count == h_fs)begin    //if at right of screen, reset
            h_count <= 0;
            v_count <= v_count + 1;
            if(v_count == v_fs) v_count <= 0;   //if at bottom of screen, reset to top left
        end
    end
    
    //now vsync and hsync
    always @(posedge vgaClk)begin
        //hsync 
        if(h_count >= (h_fp + h_vis - 1) && h_count < (h_fp + h_vis + h_sp - 1)) hsync_reg <= h_pol;
        else hsync_reg <= ~h_pol;
        
        //vsync
        if(v_count > (v_fp + v_vis - 1) && v_count < (v_fp + v_vis + v_sp - 1))vsync_reg <= v_pol;
        else vsync_reg <= ~v_pol;       
    end
    //////////////////////////////////////////////////////
    assign x = h_count;
    assign y = v_count;
    assign valid = (h_count < h_vis && v_count < v_vis);    //if in visible area
    assign vsync = vsync_reg;
    assign hsync = hsync_reg;
    
endmodule   //vga_timing///////////////////////////////////////