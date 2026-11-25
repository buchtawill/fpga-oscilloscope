`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 05/10/2023 11:27:43 PM
// Design Name: 
// Module Name: twos_comp_to_floatDiv512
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


module twos_comp_to_floatDiv512(
    input  [9:0] value,
    output [31:0] float_out
    );
    
    wire [9:0] twosCompOfInput;
    
    reg [22:0] mantissa;
    reg [7:0] exponent;    
    wire [8:0] nonSignBits;
    
    assign twosCompOfInput = (~value[8:0]) + 1;
    assign nonSignBits = value[8:0];
    
    //value[9] keeps the sign
    assign float_out = {value[9], exponent, mantissa};
    
    //1 sign, 8 exponent, 23 mantissa
    //[31],   [30:23],   [22:0]    
    //(-1)^sign * 1.mantissa ^ (exponent - 127)
    
    
    always @ (*)begin
    
        //if negative, use the 2's complement 
        //find leading 1
        if(value[9])begin
            if(twosCompOfInput[8])begin
                mantissa = {twosCompOfInput[7:0], 15'd0};
                exponent = 8'd126; 
            end
            else if(twosCompOfInput[7])begin
                mantissa = {twosCompOfInput[6:0], 16'd0};
                exponent = 8'd125; 
            end
            else if(twosCompOfInput[6])begin
                mantissa = {twosCompOfInput[5:0], 17'd0};
                exponent = 8'd124; 
            end
            else if(twosCompOfInput[5])begin
                mantissa = {twosCompOfInput[4:0], 18'd0};
                exponent = 8'd123; 
            end
            else if(twosCompOfInput[4])begin
                mantissa = {twosCompOfInput[3:0], 19'd0};
                exponent = 8'd122; 
            end
            else if(twosCompOfInput[3])begin
                mantissa = {twosCompOfInput[2:0], 20'd0};
                exponent = 8'd121; 
            end
            else if(twosCompOfInput[2])begin
                mantissa = {twosCompOfInput[1:0], 21'd0};
                exponent = 8'd120; 
            end
            else if(twosCompOfInput[1])begin
                mantissa = {twosCompOfInput[0], 22'd0};
                exponent = 8'd119; 
            end
            else if(twosCompOfInput[0])begin
                mantissa = 23'd0;
                exponent = 8'd118;
            end
            else begin
                mantissa = 23'd0;
                exponent = 8'd0;
            end
        end
        //if positive use the magnitude
        else begin
            if(nonSignBits[8])begin
                mantissa = {nonSignBits[7:0], 15'd0};
                exponent = 8'd126;
            end
            else if(nonSignBits[7])begin
                mantissa = {nonSignBits[6:0], 16'd0};
                exponent = 8'd125;
            end
            else if(nonSignBits[6])begin
                mantissa = {nonSignBits[5:0], 17'd0};
                exponent = 8'd124;
            end
            else if(nonSignBits[5])begin
                mantissa = {nonSignBits[4:0], 18'd0};
                exponent = 8'd123;
            end
            else if(nonSignBits[4])begin
                mantissa = {nonSignBits[3:0], 19'd0};
                exponent = 8'd122;
            end
            else if(nonSignBits[3])begin
                mantissa = {nonSignBits[2:0], 20'd0};
                exponent = 8'd121;
            end
            else if(nonSignBits[2])begin
                mantissa = {nonSignBits[1:0], 21'd0};
                exponent = 8'd120;
            end
            else if(nonSignBits[1])begin
                mantissa = {nonSignBits[0], 22'd0};
                exponent = 8'd119;
            end
            else if(nonSignBits[0])begin
                mantissa = 23'd0;
                exponent = 8'd118;
            end
            else begin
                mantissa = 23'd0;
                exponent = 8'd0;
            end
        end
    
    end
    
    
endmodule


