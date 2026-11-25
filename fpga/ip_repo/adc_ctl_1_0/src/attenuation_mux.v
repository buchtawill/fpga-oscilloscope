`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 05/08/2023 05:11:14 PM
// Design Name: 
// Module Name: attenuation_mux
// Project Name: 
// Target Devices: 
// Tool Versions: 2022.1
// Description: 
// This module monitors the 10 input bits as well as the OR signal from the ADC,
// and will control the relays to attenuate the input signal accordingly.
// A more fitting name for this module might be "attenuation controller"
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////


module attenuation_mux(
    input         clk,
    input   [9:0] adcVal,
    input         ADC_OR,
    output [31:0] atten_float,
    output  [1:0] gain,
    output  [1:0] k1k0
    );
    
    //attenuation values in hex as 32 bit float
    localparam half     = 32'h3f000000; //0.5
    localparam unity    = 32'h3f800000; //1.0
    localparam twohalf  = 32'h40200000; //2.5
    localparam five     = 32'h40a00000; //5
    localparam ten      = 32'h41200000; //10
    localparam twenty   = 32'h41a00000; //20
    localparam fault    = 32'h00000000; //if an unaccepted input
    
    localparam S_20     = 3'd6;
    localparam S_10     = 3'd5;
    localparam S_5      = 3'd4;
    localparam S_2_5    = 3'd3;
    localparam S_1      = 3'd2;
    localparam S_05     = 3'd1;
    
    reg [31:0] atten_reg; //float representation of the attenuation
    
    reg [9:0] running_max;
    reg [3:0] gain_attenuation;
    reg [2:0] state_reg, prev_state;
    
    assign gain = gain_attenuation[3:2];
    assign k1k0 = gain_attenuation[1:0];
    assign atten_float = atten_reg;
    
    //control the relays and op amp gain stage
    always @(*)begin
        case(atten_reg)
        half    : gain_attenuation = 4'b1011;
        unity   : gain_attenuation = 4'b0111;
        twohalf : gain_attenuation = 4'b1001;
        five    : gain_attenuation = 4'b0101;
        ten     : gain_attenuation = 4'b1000;
        twenty  : gain_attenuation = 4'b0100;
        fault   : gain_attenuation = 4'b0000; //disable both op amps
    endcase
    end
    
    
    initial begin
        atten_reg <= twenty;
        state_reg <= S_20;
    end
    //this always block will monitor the adc value and set the corresponding 
    //attenuation factor, starting conservatively at dividing by 20 and working its way
    //up the ladder, trying to get as close to full scale range as possible
    always@(posedge clk)begin
        atten_reg <= unity;
    end
    
    
endmodule

    //attenuation is set by this module: {0.5, 1, 2.5, 5, 10, 20}
    //{k1, k0} k0 is legacy k2
    //00: 20
    //01: 5
    //10: 20
    //11: 1   
    //{gainCtl1, gainCtl0}
    //00: off
    //01: unity
    //10: gain of 2
    //11: off
    //{gain1, gain0, k1, k0}   
/*
always @(*)begin
        case({gain, k1k0})
            4'b0000: atten_reg = fault;
            4'b0001: atten_reg = fault;
            4'b0010: atten_reg = fault;
            4'b0011: atten_reg = fault;
            
            //if gain == 1, unity. if gain == 2, mult x 2
            4'b0100: atten_reg = twenty;    //unity
            4'b0101: atten_reg = five;      //unity
            4'b0110: atten_reg = twenty;    //unity
            4'b0111: atten_reg = unity;     //unity
            4'b1000: atten_reg = ten;       //x2
            4'b1001: atten_reg = twohalf;   //x2
            4'b1010: atten_reg = ten;       //x2
            4'b1011: atten_reg = half;      //x2
            
            4'b1100: atten_reg = fault;
            4'b1101: atten_reg = fault;
            4'b1110: atten_reg = fault;
            4'b1111: atten_reg = fault;
        endcase
    end
    */
