// ad9215_adc_if.sv: AD9215 pin interface (adc_clk domain).
//  - forwards adc_clk to the ADC CLK pin through an ODDR (D1=1, D2=0)
//  - captures D[9:0] / OR in IOB flops on the rising edge of adc_clk
//    (AD9215 tOD = 2.5..6.5 ns after its CLK edge; the forwarded clock adds the
//    ODDR + pad + trace delay, so at 50 MSPS the word is stable well before the
//    next edge. At 100 MSPS the IO timing has to be re-checked with board
//    constraints: phase-shifted capture clock or IDELAY.)
//  - converts offset binary to two's complement (invert MSB) when offset_bin
// raw_ovr is the IOB-registered OR pin (1 cycle after the pins), used by the
// low-Z clamp. code/ovr are 2 cycles after the pins.
`timescale 1ns / 1ps
module ad9215_adc_if (
    input  logic              clk,
    input  logic              rst,
    // pins
    input  logic [9:0]        adc_d,
    input  logic              adc_or,
    output logic              adc_clk_out,
    // config (quasi-static, already in the clk domain)
    input  logic              offset_bin,   // 1: ADC outputs offset binary
    // samples
    output logic signed [9:0] code,
    output logic              ovr,
    output logic              raw_ovr
);
    ODDR #(.DDR_CLK_EDGE("SAME_EDGE"), .INIT(1'b0), .SRTYPE("SYNC")) u_clk_fwd (
        .Q(adc_clk_out), .C(clk), .CE(1'b1), .D1(1'b1), .D2(1'b0), .R(1'b0), .S(1'b0));

    (* IOB = "TRUE" *) logic [9:0] d_q;
    (* IOB = "TRUE" *) logic       or_q;
    always_ff @(posedge clk) begin
        d_q  <= adc_d;
        or_q <= adc_or;
    end
    assign raw_ovr = or_q;

    always_ff @(posedge clk) begin
        if (rst) begin
            code <= '0;
            ovr  <= 1'b0;
        end else begin
            code <= offset_bin ? {~d_q[9], d_q[8:0]} : d_q;
            ovr  <= or_q;
        end
    end
endmodule
