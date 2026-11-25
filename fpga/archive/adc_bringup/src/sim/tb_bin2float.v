`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 05/08/2023 06:42:07 AM
// Design Name: 
// Module Name: tb_bin2float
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


module tb_bin2float();

reg  [9:0] adcVal;
wire [31:0] float;

bin_to_float b2f (.binIn(adcVal), .float(float));

initial 
    begin
        adcVal = 10'd1023;
        #50;
        adcVal = 10'd500;
        #50;
        adcVal = 10'd12;
        #50;
        $stop;
    end


endmodule


