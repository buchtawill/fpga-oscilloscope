`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 05/10/2023 05:16:06 PM
// Design Name: 
// Module Name: adc_dealer_tb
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


module adc_dealer_tb();
    reg clk;
    wire [1:0] k1k0;
    reg [9:0] testVal, d, dd, ddd, dddd, ddddd, dddddd, ddddddd;
    wire [31:0] calced_voltage;

    adc_fsm dut(
        .clkin(clk),
        .adcVal(testVal),
        .adcOR(1'b0),
        .k1k0(k1k0),
        .k_50ohm(),
        .k_acCplBar(),
        .voltagef(calced_voltage)
    );
    
    real x;
    
    always begin
        clk <= 1'b0;
        #5;
        clk <= 1'b1;
        #5;
    end
    
    initial begin
    $timeformat(-9, 2, "ns", 6); //6 digits, nanoseconds, 2 decimal places
    testVal <= 10'b0000000000;
    clk <= 0;
    
        repeat(1030) begin
            @(posedge clk)
            d <= testVal;
            dd <= d;
            ddd <= dd;
            dddd <= ddd;
            ddddd <= dddd;
            dddddd <= ddddd;
            ddddddd <= dddddd;
            x = calced_voltage;
            
//            $display("Time %t: TestVal: %d. Received: %h", $realtime, testVal, calced_voltage);
            $display("%d\n%b", ddddddd, calced_voltage);
            //$display("TestVal: %5d. Received: \t%b", ddddddd, calced_voltage);
            if(calced_voltage == 32'h80000000 || calced_voltage == 32'h00000000) $display("!!!!!!!ERROR!!!!!!");
            testVal <= testVal + 1;
        end
        $stop;
    end

endmodule





