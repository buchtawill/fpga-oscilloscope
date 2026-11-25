`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: Me
// Engineer: Will Buchta
// 
// Create Date: 05/19/2023 11:15:05 PM
// Design Name: Oscope_microblaze_base
// Module Name: seven_seg
// Project Name: FPGA oscilloscope
// Target Devices: FPGA O-Scope
// Tool Versions: 2023.1
// Description: seven segment controller for general purpose use
// 
// Dependencies: 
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
    output wire [6:0] seg,   //output controlling segments (cathodes)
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
    reg [20:0]  muxCounter;   //create a slow clock
    reg [3:0]   anVal;        //physical anode connections
    
    //parameter MAX_CNT = 125000 - 1; //25MHz to 100Hz = 250000
    parameter MAX_CNT = 500000 - 1; //100MHz in to 200Hz = 500_000
    
    assign seg = currentSeg;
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
        2'd0: begin          
            currentVal = inD;     
            anVal = 4'b1110;       
            end
        2'd1: begin          
            currentVal = inC;     
            anVal = 4'b1101;         
            end
        2'd2: begin          
            currentVal = inB;     
            anVal = 4'b1011;         
            end
        2'd3: begin          
            currentVal = inA;     
            anVal = 4'b0111;          
            end
        
        default: anVal = 4'b1111;      //default all off
        endcase
    end
    
    //seven segment decoder: map 4 bit number to hex representation
    always @ (*) begin
        case(currentVal)
            0:  currentSeg = ZERO; 
            1:  currentSeg = ONE;  
            2:  currentSeg = TWO;  
            3:  currentSeg = THREE;
            4:  currentSeg = FOUR; 
            5:  currentSeg = FIVE; 
            6:  currentSeg = SIX; 
            7:  currentSeg = SEVEN;
            8:  currentSeg = EIGHT;
            9:  currentSeg = NINE; 
            10: currentSeg = A;    
            11: currentSeg = B;    
            12: currentSeg = C;    
            13: currentSeg = D;    
            14: currentSeg = E;    
            15: currentSeg = F;    
        endcase
    end

endmodule
