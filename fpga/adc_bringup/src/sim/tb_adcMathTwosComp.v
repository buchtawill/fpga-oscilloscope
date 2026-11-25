`timescale 1ns / 1ps

//testbench to make sure the adc_math_twos_comp module will calculate the voltage correctly
//as well as monitor the voltage
module tb_adcMathTwosComp(    );

    reg clk, adcOR;
    reg [9:0] valSent, valSent_d;
    wire [31:0] result, debugVal;
    wire multException;
   
    adc_math_twos_comp dut(.clkin(clk), .adcVal(valSent), .adc_or(adcOR),
                           .voltagef(result), .gain(), .k1k0());
    
    always begin
        clk <= 1'b0;
        #5;
        clk <= 1'b1;
        #5;
    end
    
    initial begin
    clk <= 1'b0;
    valSent <= 10'b1000000000; 
    
//        repeat (1025) begin
//            @(posedge clk)
//            //$display("Value sent: %b (%d), received: %h. Before mult: %h", 
//            //    valSent_d, valSent_d, result, debugVal);
//            if(result != debugVal)begin
//                $display("ERROR: Expected %h, got %h", debugVal, result);
//            end
//            valSent_d <= valSent;
//            valSent <= valSent + 1;
    
//        end
    repeat (50) @(posedge clk);
    $stop;
    end

endmodule
