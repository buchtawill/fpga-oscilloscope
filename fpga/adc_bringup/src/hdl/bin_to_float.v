`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: JWB
// 
// Create Date: 05/08/2023 05:57:11 AM
// Design Name: FPGA Oscilloscope
// Module Name: bin_to_float
// Project Name: ADC Bringup
// Target Devices: Custom Artix 7 board
// Tool Versions: 2022.1
// Description: 
// Converts a 10 bit number to its floating point representation
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// Sign bit will always be positive as input is not signed
// Also don't have to worry about negative exponents
// 1 sign bit, 8 exponent, 23 mantissa
// number = (-1)^s * mantissa ^ (exponent - 127
// EXAMPLE TO CONVERT 1005 TO FLOAT
// Binary: 1111101101
// Find most significant 1
// 1.111101101 * 2 ^ 9
// mantissa = 111101101 with trailing zeros
// exponent = 127 + 9
// sign = 0
// 22 21 20 19 18 17 16 15 14 13 12 11 10 9 8 7 6 5 4 3 2 1 0
//////////////////////////////////////////////////////////////////////////////////
module bin_to_float(
    input [9:0] binIn,
    output [31:0] float
    );
    
    reg  [7:0] exponent;
    reg  [22:0] mantissa;
    always @(*)begin
        if(binIn[9]) begin
            //last 9 bits of input
//            mantissa[22:14] = binIn[8:0];
            mantissa = {binIn[8:0], 14'd0};
            exponent = 8'd136; // 9 + 127
        end
        else if(binIn[8]) begin 
            mantissa = {binIn[7:0], 15'd0};
            exponent = 8'd135;      
        end
        else if(binIn[7]) begin 
            mantissa = {binIn[6:0], 16'd0};
            exponent = 8'd134;
        end
        else if(binIn[6]) begin 
            mantissa = {binIn[5:0], 17'd0};
            exponent = 8'd133;
        end
        else if(binIn[5]) begin 
            mantissa = {binIn[4:0], 18'd0};
            exponent = 8'd132;
        end
        else if(binIn[4]) begin 
            mantissa = {binIn[3:0], 19'd0};
            exponent = 8'd131;
        end
        else if(binIn[3]) begin 
            mantissa = {binIn[2:0], 20'd0};
            exponent = 8'd130;
        end
        else if(binIn[2]) begin 
            mantissa = {binIn[1:0], 21'd0};
            exponent = 8'd129;
        end
        else if(binIn[1]) begin 
            mantissa = {binIn[0], 22'd0};
            exponent = 8'd128;
        end
        else if(binIn[0]) begin 
            mantissa = 23'd0;
            exponent = 8'd127;
        end
    end

    assign float[31] = 1'b0;
    assign float[30:0] = {exponent, mantissa};
    
endmodule
