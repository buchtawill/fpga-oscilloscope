`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 05/11/2023 01:03:18 PM
// Design Name: 
// Module Name: attenuation_mux_twosComp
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

//Same module as attenuation_mux, but will monitor a two's comp number
//instead of offset binary
module attenuation_mux_twosComp(
    input         clk,
    input   [9:0] adcVal,
    input         ADC_OR,
    input         sampling_canrstBar,
    output        att_increased,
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
    
    wire [8:0] magnitude;
    assign magnitude = adcVal[9] ? (~adcVal[8:0] + 1) : (adcVal[8:0]);
    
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
        //atten_reg <= twenty;
        state_reg <= S_20;
       // att_changed <= 1'b0;
    end
    
    //this always block will monitor the adc value and set the corresponding 
    //attenuation factor, starting conservatively at dividing by 20 and working its way
    //up the ladder, trying to get as close to full scale range as possible
    
    //if a sequence has finished, can decrease attenuation
    always@(posedge clk)begin
    
//    if(ADC_OR == 1'b0)atten_reg <= five;
//    else atten_reg <= twenty;
    atten_reg <= five;
//        atten_reg <= unity;
//        if(magnitude > 500 || ADC_OR == 1'b1)begin
//            att_changed <= 1'b1;
//        end
    end
endmodule
