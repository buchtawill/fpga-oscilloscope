// ad9215_lowz_det.sv: low-Z clamp detector (adc_clk domain).
// Counts consecutive full-rate overrange samples on the raw ADC OR pin (before
// the test source and the decimator). When `en` and the run reaches `threshold`
// (0 is treated as 1), `fire` pulses for one cycle; the run counter then restarts,
// so a persistent overrange fires again every max(threshold, COOLDOWN) samples.
// The COOLDOWN spacing keeps the pulses far enough apart for the xpm_cdc_pulse
// that carries them to aclk.
`timescale 1ns / 1ps
module ad9215_lowz_det #(
    parameter int COOLDOWN = 32
) (
    input  logic        clk,
    input  logic        rst,
    input  logic        en,
    input  logic [15:0] threshold,
    input  logic        raw_ovr,
    output logic        fire
);
    logic [15:0] run;
    logic [$clog2(COOLDOWN+1)-1:0] cool;
    logic [15:0] thr;
    assign thr = (threshold == 16'd0) ? 16'd1 : threshold;

    always_ff @(posedge clk) begin
        fire <= 1'b0;
        if (rst || !en) begin
            run  <= '0;
            cool <= '0;
        end else begin
            if (cool != '0) cool <= cool - 1'b1;
            if (!raw_ovr) begin
                run <= '0;
            end else if (run + 16'd1 >= thr && cool == '0) begin
                run  <= '0;
                fire <= 1'b1;
                cool <= COOLDOWN[$bits(cool)-1:0];
            end else if (run != 16'hFFFF) begin
                run <= run + 16'd1;
            end
        end
    end
endmodule
