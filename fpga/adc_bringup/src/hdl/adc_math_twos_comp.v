`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 05/11/2023 12:59:48 PM
// Design Name: 
// Module Name: adc_math_twos_comp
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


module adc_math_twos_comp(
    input         clkin,
    input  [9:0]  adcVal,
    input         adc_or,
    output [31:0] voltagef,
    //output        flag_restart, //goes high if the attenuation is increased
    output [1:0]  gain,
    output [1:0]  k1k0
    );
    
    wire [31:0] toMult;
    wire [31:0] attenuation;
    reg  [31:0] adcAsFloatReg, attenuation_d;
    assign floatb4mult = adcAsFloatReg;
    
    attenuation_mux_twosComp monitor(.clk(clkin),
                                     .adcVal(adcVal),
                                     .ADC_OR(adc_or),
                                     .atten_float(attenuation),
                                     .gain(gain), .k1k0(k1k0));
    
    calc_voltage_2scomp math(.clk(clkin), .adcVal(adcVal), 
                             .attenuation(attenuation),
                             .voltagef(voltagef));
                              
    always @(posedge clkin) begin
        adcAsFloatReg <= toMult;
        attenuation_d <= attenuation;
    end
    
endmodule
