`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 05/11/2023 12:03:13 AM
// Design Name: 
// Module Name: tb_2sCompToFloatVoltageDiv512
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

//tests a module that will take a 10 bit 2's comp number, 
//convert it to a float, and divide it by 512
module tb_2sCompToFloatVoltageDiv512();

    reg [9:0] valSent;
    reg clk;
    wire [31:0] received;

    always begin
        clk <= 1'b0;
        #5;
        clk <= 1'b1;
        #5;
    end
    
    twos_comp_to_floatDiv512 dut(.value(valSent), .float_out(received));
    
    initial begin
    clk <= 1'b0;
    valSent <= 10'b0;
    
        repeat(1024)begin
            @(posedge clk)
            //$display("Value sent: %b (%d), received: %b", valSent, valSent, received);
            $display("%b\n%b", valSent, received);
            valSent <= valSent + 1;
        end
    
    $stop;
    end

endmodule
