`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 05/11/2023 04:23:07 PM
// Design Name: 
// Module Name: calc_voltage_2scomp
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


module calc_voltage_2scomp(
    input  [9:0]  adcVal,
    input         clk,
    input  [31:0] attenuation,
    output [31:0] voltagef
    );
    
    wire [31:0] toMult;
    reg  [31:0] adcAsFloatReg, attenuation_d;
    
    twos_comp_to_floatDiv512 math(.value(adcVal), .float_out(toMult));
    
    Multiplication multiplier(.a_operand(adcAsFloatReg), .b_operand(attenuation_d),
                              .result(voltagef), .Exception(exceptiondebug), .Overflow(), .Underflow());
    
    always @(posedge clk)begin
        attenuation_d <= attenuation;
        adcAsFloatReg <= toMult;
    end
    
endmodule
