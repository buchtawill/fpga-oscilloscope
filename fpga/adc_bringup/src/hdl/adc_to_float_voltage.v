`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: Will Buchta
// 
// Create Date: 05/09/2023 03:10:25 PM
// Design Name: ADC_Bringup
// Module Name: adc_to_float_voltage
// Project Name: FPGA oscilloscope
// Target Devices: custom Artix 7 board
// Tool Versions: 2022.1
// Description: This module creates a three stage pipeline to perform the following
//   calculation: voltage = ((adc_data - 512) / 512) * attenuation
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// see license
//////////////////////////////////////////////////////////////////////////////////


module adc_to_float_voltage(
    input  [9:0] adc_data,
    input  [31:0] attenuation,
    output [31:0] voltage,
    input clk
    );
    
    
    wire [31:0] rawFloat, subRes, divRes;
    reg  [31:0] att_val_float_d, att_val_float_dd, att_val_float_ddd;
    reg  [31:0] pipe_raw, pipe_sub, pipe_div;
    
    //convert 10 ADC bits to floating point
    bin_to_float b2f(.binIn(adc_data), .float(rawFloat));
    
    //subtract 512 (as 32 bit float) from the result
    Addition_Subtraction sub512(.a_operand(pipe_raw), 
                            .b_operand(32'h44000000), //512 as a float
                            .AddBar_Sub(1),
                            .Exception(),
                            .result(subRes));
    
    //bits [30:23] are exponent
    //divide by 512 by subtracting 9 from the exponent
    //                  sign        exponent               mantissa
    assign divRes = {pipe_sub[31], (pipe_sub[30:23] - 8'd9), pipe_sub[22:0]};
    
    
    //multiply by the attenuation
    wire multEx, multOverflow, multUnderflow;
    wire [31:0] bncVoltage;
    Multiplication mult_by_atten(.a_operand(pipe_div), .b_operand(att_val_float_ddd), 
                        .Exception(multEx), .Overflow(multOverflow),
                        .Underflow(multUnderflow), .result(bncVoltage));
    assign voltage = bncVoltage;
                        
    always @(posedge clk)begin
        pipe_raw <= rawFloat;
        pipe_sub <= subRes;
        pipe_div <= divRes;
        
        att_val_float_d   <= attenuation;
        att_val_float_dd  <= att_val_float_d;
        att_val_float_ddd <= att_val_float_dd;
    end
    
    
endmodule
