`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: WPI
// Engineer: JWB
// 
// Create Date: 01/19/2023 
// Design Name: ECE3829 Lab 2
// Module Name: seven_seg
// Project Name: Lab 2
// Target Devices: Basys3 
// Tool Versions: 2022.1
// Description: Takes 4 4-bit inputs and muxes them to one of four seven segment displays
// 
// Dependencies: none
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////


module seven_seg(
    input [3:0] inA,    //leftmost display
    input [3:0] inB,    //...
    input [3:0] inC,    //...
    input [3:0] inD,    //rightmost display
    input rst_n,        //active low resest
    input clk,          //100 MHz clk
    output reg [6:0] seg,   //output controlling segments (cathodes)
    output wire [3:0] an     //output controlling anodes
    );
    
    //Map numbers to Seven seg display
    parameter ZERO  = 7'b1000000;
    parameter ONE   = 7'b1111001;
    parameter TWO   = 7'b0100100;
    parameter THREE = 7'b0110000;
    parameter FOUR  = 7'b0011001;
    parameter FIVE  = 7'b0010010;
    parameter SIX   = 7'b0000010;
    parameter SEVEN = 7'b1111000;
    parameter EIGHT = 7'b0000000;
    parameter NINE  = 7'b0010000;
    parameter A     = 7'b0001000;
    parameter B     = 7'b0000011;
    parameter C     = 7'b1000110;
    parameter D     = 7'b0100001;
    parameter E     = 7'b0000110;
    parameter F     = 7'b0001110;
    
    reg [6:0]   currentSeg;   //storage of segment value
    reg [3:0]   currentVal;   //storage of value to be displayed
    reg [1:0]   currDig;      //current anode 
    reg [19:0]  muxCounter;   //create a slow clock
    reg [3:0]   anVal;        //physical anode connections
    
    parameter MAX_CNT = 250000 - 1; //100MHz to 100Hz = 1000000
    
    assign an = rst_n ? anVal : 4'b1111;    //turn off display during reset
    
    always @(posedge clk)begin          //produces a slow clock to MUX thru display
        muxCounter <= muxCounter+1;
        if(muxCounter == MAX_CNT)begin
            currDig <= currDig + 1;
            muxCounter <= 0;
        end
    end
    
    //4 bit 4x1 MUX
    always @ (*)begin   
        case(currDig)
        2'b00: begin          
            currentVal = inA;       //value to be displayed is inA
            anVal = 4'b0111;        //turn on leftmost PNP
            end
        2'b01: begin          
            currentVal = inB;       //value to be displayed is inB
            anVal = 4'b1011;        //turn on left-middle PNP
            end
        2'b10: begin               
            currentVal = inC;       //value to be displayed is inC
            anVal = 4'b1101;        //turn on right-middle PNP     
            end
        2'b11: begin             
            currentVal = inD;       //value to be displayed is inD
            anVal = 4'b1110;        //turn on rightmost PNP     
            end
        default: anVal = 4'b1111;   //default all off
        endcase
    end
    
    //seven segment decoder: map 4 bit number to hex representation
    always @ (*) begin
        case(currentVal)
            0:  seg = ZERO; 
            1:  seg = ONE;  
            2:  seg = TWO;  
            3:  seg = THREE;
            4:  seg = FOUR; 
            5:  seg = FIVE; 
            6:  seg = SIX; 
            7:  seg = SEVEN;
            8:  seg = EIGHT;
            9:  seg = NINE; 
            10: seg = A;    
            11: seg = B;    
            12: seg = C;    
            13: seg = D;    
            14: seg = E;    
            15: seg = F;    
        endcase
    end

endmodule
