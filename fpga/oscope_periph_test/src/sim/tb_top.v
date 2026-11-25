`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 06/10/2023 04:17:53 PM
// Design Name: 
// Module Name: tb_top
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


module tb_top( );

reg clk;
wire rx_in_fpga_out;
always begin
    clk <= ~clk;
    #5;
end

initial begin
    clk <= 1'b0;
    repeat(5000)@(posedge clk);
    $stop;
end

top DUT(
    .clk100(clk),
    .ft_rx_in_fpga_tx_out(rx_in_fpga_out)
);

endmodule
