`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 05/08/2023 09:17:49 AM
// Design Name: 
// Module Name: adc_fsm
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

//module designed for OFFSET BINARY INPUT. Two math modules running at half speed
//to alternate processing data
module adc_fsm(
    input   clkin,
    //input   start,
    input   [9:0] adcVal,
    input   adcOR,
    //output  clk_out,
    //output  pDwn,
    output  [1:0] k1k0,
    output        k_50ohm,
    output        k_acCplBar,
    output  [1:0] gain_ctl,
    output  [31:0] voltagef
    );
    
    //voltage at BNC = (code - 512) * attenuation / 512
    //attenuatino calculated and controlled by attenuation_mux.v
    
    localparam A_20     = 3'd6;
    localparam A_10     = 3'd5;
    localparam A_5      = 3'd4;
    localparam A_2_5    = 3'd3;
    localparam A_1      = 3'd2;
    localparam A_05     = 3'd1;
    
    
    wire [31:0] att_val_float, voltagefA, voltagefB;
    reg [9:0] adcA, adcB;
    reg calculation_chooser;
    
    reg clk_half_ctl;
    wire clk_half;
    
    initial begin
        clk_half_ctl <= 0;
        calculation_chooser <= 0;
        adcA <= 10'd0;
        adcB <= 10'd0;  
    end
    always @(posedge clkin) clk_half_ctl <= ~clk_half_ctl;
    assign clk_half = clk_half_ctl;
    
//    clk_wiz_0 clkwizard(
//    .clk_50(clk_50m), 
//    .clk_100(clk_100m),  
//    .reset(), 
//    .locked(), 
//    .clk_in1(clkin));     
 
    //this mux controls the relays and op amp gain stage
    //need to delay this by two cycles to match the pipeline delay
    attenuation_mux atmux(  .adcVal(adcVal), .ADC_OR(adcOR), .clk(clkin),
                            .atten_float(att_val_float),
                            .gain(gain_ctl),
                            .k1k0(k1k0));
    
//    operates on alternating ADC data points

    
    adc_to_float_voltage vout_calculation_a( .adc_data(adcA), .clk(clk_half),
                          .attenuation(att_val_float), .voltage(voltagefA));  
    
    adc_to_float_voltage vout_calculation_b( .adc_data(adcB), .clk(clk_half),
                          .attenuation(att_val_float), .voltage(voltagefB));
             
    assign k_acCplBar = 1'b1;   //DC coupling
    assign k_50ohm = 1'b0;      //1MOhm
    
    assign voltagef = clk_half ? voltagefA : voltagefB;
    
    always @(posedge clkin)begin
        calculation_chooser <= ~calculation_chooser;
        if(calculation_chooser) adcA <= adcVal;
        else                    adcB <= adcVal;
    end

    
    //state machine
    
    
    //next state logic
    
    
endmodule



