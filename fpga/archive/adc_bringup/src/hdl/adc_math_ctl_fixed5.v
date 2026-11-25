`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Test to control getting 128 samples from ADC at a fixed attenuation of 5
//////////////////////////////////////////////////////////////////////////////////



module adc_math_ctl_fixed5(
    input         clkin,
    input  [9:0]  adcVal,
    input         adc_or,
    output [31:0] voltagef,
    output [1:0]  gain,
    output [1:0]  k1k0
    );
    
    
endmodule
