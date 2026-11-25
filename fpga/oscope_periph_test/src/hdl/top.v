`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 04/16/2023 06:38:54 PM
// Design Name: 
// Module Name: top
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////


module top(
    input clk100,
//    input wire [1:0] btn,
    output [7:0] red,
    output [7:0] green,
    output [7:0] blue,
    output vgaClkOut,
    output hsync,
    output vsync,
    output [6:0] seg,
    output [3:0] an,
    //input rst
    output ft_rx_in_fpga_tx_out,
//    input rx
    //stm32 signals and DAC control. STM32 is master in this case
    input stspi_ss,
    input stspi_sck,
    input stspi_mosi,
    output stspi_miso,
    
    output dac_ld,
    output dac_sck,
    output dac_sdi
    );
    
    assign dac_ld = stspi_ss;
    assign dac_sck = stspi_sck;
    assign dac_sdi = stspi_mosi;
    
    //state machine to send '9' over UART repeatedly
    reg uartStart, uartState, nextState;
    wire txdone;
    reg [25:0] waitClkCounter;
    
    initial begin
        uartState <= 1'b0;
        uartStart <= 1'b0;
        nextState = 1'b0;
    end
    
    always @(posedge clk100)begin
    uartState <= nextState;
    case(uartState)
    1'b0:begin
        uartStart <= 1'b1;
        waitClkCounter <= 26'd0;
    end
    1'b1:begin
        uartStart <= 1'b0;
        waitClkCounter <= waitClkCounter + 1;
    end
    endcase
    end
    always @(*)begin
        case(uartState)
            1'b0: nextState = 1'b1;
        //    1'b1: if(waitClkCounter == 26'd67108854)nextState = 1'b0;
            1'b1: if(waitClkCounter == 26'd2000)nextState = 1'b0;
        endcase
    end
    
    uart_tx #(.CLKS_PER_BIT(868)) txuart(
    .i_Clock(clk100),
    .i_Tx_DV(uartStart),
    .i_Tx_Byte(8'h39),
    .o_Tx_Serial(ft_rx_in_fpga_tx_out),
    .o_Tx_Done(txdone)
    );
    
      
    
    seven_seg u3(
        .inA(4'hB),
        .inB(4'hE),
        .inC(4'hE),
        .inD(4'hF),
        .clk(clk100),
        .rst_n(1'b1),
        .seg(seg),
        .an(an)
    );
    
    wire vgaClk, valid;
    assign vgaClkOut = vgaClk;
    wire [11:0] x, y;
    wire [23:0] sum;
    
    assign sum = x + y;
    reg [23:0] outRGB;
    assign red = valid ? outRGB[23:16] : 8'b0;
    assign green = valid ? outRGB[15:8] : 8'b0;
    assign blue = valid ? outRGB[7:0] : 8'b0;
    wire [23:0] out_color;
//    reg [15:0] picX = 16'h0000, picY = 16'h0000;
    always @(*) begin
        //outRGB <= out_color;
//         outRGB <= 24'hffff00;
        if(x<183)      outRGB = 24'hFFFFFF; //white
        else if(x<366) outRGB = {8'd235, 8'd235, 8'd16};//yellow
        else if(x<549) outRGB = {8'd16, 8'd235, 8'd235};//cyan
        else if(x<732) outRGB = 24'h39FF14; //neon green
        else if(x<915) outRGB = 24'hFF10F0; //neon pink
        else if(x<1098)outRGB = 24'hFF5F1F;//neon orange
        else           outRGB = 24'h8B008B;
        
        if(y>841) begin
            outRGB = 24'h000000;
            if(x>600 && x<783)outRGB = 24'hffffff;
        end
        
    end
    
    vga_timing u2(
        .vgaClk(vgaClk),
        .x(x),
        .y(y),
        .hsync(hsync),
        .vsync(vsync),
        .valid(valid)
    );
    
//    image_rom board(
//        .x(x[7:0]),
//        .y(y[7:0]),
//        .out_color(out_color)
//    );
    
    clk_wiz_0 u1(
    .clk_out1(vgaClk),  // output clk_out1. 108MHz
    //.reset(1),        // input reset
    //.locked(locked),  // output locked
    .clk_in1(clk100)    // input clk_in1
    );   
    
    
endmodule
