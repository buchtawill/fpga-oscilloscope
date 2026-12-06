// ad9215_test_src.sv: test pattern source (adc_clk domain), inserted after the
// offset-binary conversion. Input and output are signed 10-bit codes + OR.
//
// Patterns (TEST_CTRL.PATTERN_SELECT, see ad9215_capture_pkg TEST_PAT_*):
//   0 ADC passthrough        (in_code / in_ovr)
//   1 constant               constant_code, OR = 0
//   2 ramp                   +1 code per sample, wraps -512..511, OR = 0
//   3 sawtooth  \
//   4 square     | DDS: one shared 32-bit phase accumulator (+phase_inc per clk),
//   5 triangle   | wave in Q15 [-1, +1), out = sat10(offset + amplitude * wave),
//   6 sine      /  OR = 1 when the result saturates
//   7 PRBS-15                x^15 + x^14 + 1, 10 new bits per sample, OR = 0
//   8 square (duty)    \  waveform generator, same phase accumulator, wave w in Q2.16
//   9 triangle          | (+1 = 65536), out = sat10(offset + floor(p2p * w / 2^17 + 1/2)),
//  10 sine (table)     /  OR = 1 when the result saturates. Square: +1 while
//                         phase[31:16] < duty (0 always low, >= 65536 always high).
//                         Phase of 8-10 is delayed to line up with the sine table output.
//   11-15 reserved           = passthrough
// Adding a pattern: one case arm in `scaled_wave` (legacy, amplitude), `gen_wave`
// (p2p), or `raw_word` (direct code), plus a TEST_PAT_* constant.
// Both scaled families share one multiplier: legacy amp * (w15 << 2), new p2p * w16,
// then the same (prod + 2^16) >>> 17 rounding (bit-exact with the old Q15 path).
// Note: OR produced here does not fire the low-Z clamp, which counts the raw ADC
// OR pin before this mux.
// Latency: 5 adc_clk cycles for every pattern (passthrough included).
`timescale 1ns / 1ps
module ad9215_test_src
    import ad9215_capture_pkg::*;
(
    input  logic               clk,
    input  logic               rst,
    // config (quasi-static, in the clk domain)
    input  logic [3:0]         pattern,
    input  logic [31:0]        phase_inc,
    input  logic [11:0]        amplitude,      // unsigned, codes
    input  logic signed [11:0] offset,         // codes
    input  logic signed [9:0]  constant_code,
    input  logic [10:0]        p2p,            // peak-to-peak, codes (patterns 8-10)
    input  logic [16:0]        duty,           // square high fraction, Q16 (pattern 8)
    // ADC samples
    input  logic signed [9:0]  in_code,
    input  logic               in_ovr,
    // output samples
    output logic signed [9:0]  out_code,
    output logic               out_ovr
);
    // ------------------------------------------------------------ sine ROM
    // Quarter wave, 256 entries, half-sample offset so the mirrored index is ~idx:
    //   ROM[i] = round(32767 * sin((2i+1) * pi / 1024))
    // Computed at elaboration with integer Taylor series (no real math, no files).
    localparam int ROM_AW = 8;
    localparam logic signed [63:0] PI_Q30 = 64'sd3373259426;     // round(pi * 2^30)
    function automatic logic [14:0] sin_q15(input int i);
        logic signed [63:0] x, x2, term, sum;
        x    = (64'(2 * i + 1) * PI_Q30) >>> 10;                   // angle, Q30
        x2   = (x * x) >>> 30;
        term = x;
        sum  = x;
        for (int k = 1; k <= 7; k++) begin
            term = -(((term * x2) >>> 30) / (64'(2 * k) * 64'(2 * k + 1)));
            sum  = sum + term;
        end
        sum = (sum * 64'sd32767 + 64'sd536870912) >>> 30;
        if (sum > 32767) sum = 32767;
        if (sum < 0)     sum = 0;
        return sum[14:0];
    endfunction

    (* rom_style = "distributed" *) logic [14:0] sine_rom [2**ROM_AW];
    initial begin
        for (int i = 0; i < 2**ROM_AW; i++) sine_rom[i] = sin_q15(i);
    end

    // ------------------------------------------------------------ pattern functions
    // DDS-shaped patterns: Q15 wave from the phase (16 MSBs) and the sine lookup.
    function automatic logic signed [15:0] scaled_wave(input logic [3:0] pat,
                                                       input logic [15:0] ph,
                                                       input logic signed [15:0] sine);
        logic [15:0] tri_u;
        unique case (pat)
            TEST_PAT_SAWTOOTH: return signed'({~ph[15], ph[14:0]});        // -1 .. +1 rising
            TEST_PAT_SQUARE:   return ph[15] ? -16'sd32767 : 16'sd32767;   // + first half
            TEST_PAT_TRIANGLE: begin                                       // starts at -1
                tri_u = ph[15] ? 16'h7FFF - {ph[14:0], 1'b0} : 16'h8000 + {ph[14:0], 1'b0};
                return signed'(tri_u);
            end
            TEST_PAT_SINE:     return sine;
            default:           return 16'sd0;
        endcase
    endfunction

    function automatic logic is_scaled(input logic [3:0] pat);
        return pat inside {TEST_PAT_SAWTOOTH, TEST_PAT_SQUARE, TEST_PAT_TRIANGLE, TEST_PAT_SINE};
    endfunction

    function automatic logic is_gen(input logic [3:0] pat);
        return pat inside {TEST_PAT_SQUARE_DUTY, TEST_PAT_TRIANGLE_P2P, TEST_PAT_SINE_LUT};
    endfunction

    // waveform generator: Q2.16 wave from phase[31:15] (aligned with the sine table output)
    function automatic logic signed [17:0] gen_wave(input logic [3:0] pat,
                                                    input logic [16:0] ph,
                                                    input logic [16:0] duty_q16,
                                                    input logic signed [17:0] sine);
        logic signed [17:0] q;
        q = signed'({1'b0, ph[15:0], 1'b0});                               // 0 .. 131070
        unique case (pat)
            TEST_PAT_SQUARE_DUTY:  return ({1'b0, ph[16:1]} < duty_q16) ? 18'sd65536 : -18'sd65536;
            TEST_PAT_TRIANGLE_P2P: return ph[16] ? 18'sd65536 - q : q - 18'sd65536;  // -1 at phase 0
            TEST_PAT_SINE_LUT:     return sine;
            default:               return 18'sd0;
        endcase
    endfunction

    // Direct-code patterns: {code, ovr}
    function automatic logic [10:0] raw_word(input logic [3:0] pat,
                                             input logic signed [9:0] adc_code, input logic adc_ovr,
                                             input logic signed [9:0] cst,
                                             input logic [9:0] ramp, input logic [9:0] prbs);
        unique case (pat)
            TEST_PAT_CONSTANT: return {cst,  1'b0};
            TEST_PAT_RAMP:     return {ramp, 1'b0};
            TEST_PAT_PRBS:     return {prbs, 1'b0};
            default:           return {adc_code, adc_ovr};   // ADC + reserved
        endcase
    endfunction

    // PRBS-15, 10 steps per sample
    function automatic logic [14:0] prbs_step10(input logic [14:0] s_in);
        logic [14:0] s;
        s = s_in;
        for (int k = 0; k < 10; k++) s = {s[13:0], s[14] ^ s[13]};
        return s;
    endfunction

    // ------------------------------------------------------------ s0: generators
    logic [31:0] phase;
    logic [9:0]  ramp;
    logic [14:0] lfsr;
    logic signed [9:0] in_code0;
    logic              in_ovr0;
    always_ff @(posedge clk) begin
        if (rst) begin
            phase <= '0;
            ramp  <= '0;
            lfsr  <= 15'h7FFF;
        end else begin
            phase <= phase + phase_inc;
            ramp  <= ramp + 10'd1;
            lfsr  <= prbs_step10(lfsr);
        end
        in_code0 <= in_code;
        in_ovr0  <= in_ovr;
    end

    // ------------------------------------------------------------ s1: sine ROM read
    logic [ROM_AW-1:0] rom_idx;
    logic [14:0]       rom_q;
    logic [1:0]        quad1;
    logic [15:0]       ph1;
    logic [9:0]        ramp1, prbs1;
    logic signed [9:0] in_code1;
    logic              in_ovr1;
    assign rom_idx = phase[30] ? ~phase[29 -: ROM_AW] : phase[29 -: ROM_AW];
    always_ff @(posedge clk) begin
        rom_q    <= sine_rom[rom_idx];
        quad1    <= phase[31:30];
        ph1      <= phase[31:16];
        ramp1    <= ramp;
        prbs1    <= lfsr[9:0];
        in_code1 <= in_code0;
        in_ovr1  <= in_ovr0;
    end

    // ------------------------------------------------------------ waveform generator
    // table sine from the s0 phase (free-running), phase[31:15] delayed by the same
    // SINE_LUT_LATENCY (shift register without reset) for square / triangle.
    logic signed [17:0] lut_sine;
    ad9215_sine_lut u_sine_lut (
        .clk   (clk),
        .phase (phase),
        .sine  (lut_sine)
    );

    logic [16:0] ph_dly [SINE_LUT_LATENCY];
    always_ff @(posedge clk) begin
        ph_dly[0] <= phase[31:15];
        for (int k = 1; k < SINE_LUT_LATENCY; k++) ph_dly[k] <= ph_dly[k-1];
    end

    // ------------------------------------------------------------ s2: pattern select
    logic signed [15:0] sine1;
    assign sine1 = quad1[1] ? -signed'({1'b0, rom_q}) : signed'({1'b0, rom_q});

    logic signed [17:0] wave2;        // Q2.16 scale (legacy Q15 << 2)
    logic        [11:0] coef2;        // amplitude (legacy) or p2p
    logic               scaled2;
    logic [10:0]        raw2;
    always_ff @(posedge clk) begin
        if (is_gen(pattern)) begin
            wave2 <= gen_wave(pattern, ph_dly[SINE_LUT_LATENCY-1], duty, lut_sine);
            coef2 <= {1'b0, p2p};
        end else begin
            wave2 <= {scaled_wave(pattern, ph1, sine1), 2'b00};
            coef2 <= amplitude;
        end
        scaled2 <= is_scaled(pattern) || is_gen(pattern);
        raw2    <= raw_word(pattern, in_code1, in_ovr1, constant_code, ramp1, prbs1);
    end

    // ------------------------------------------------------------ s3: amplitude multiply (DSP48)
    logic signed [30:0] prod3;        // 13 x 18 bit
    logic               scaled3;
    logic [10:0]        raw3;
    always_ff @(posedge clk) begin
        prod3   <= signed'({1'b0, coef2}) * wave2;
        scaled3 <= scaled2;
        raw3    <= raw2;
    end

    // ------------------------------------------------------------ s4: offset, round, saturate
    logic signed [14:0] scaled_val;   // |coef * wave| <= 4095, + offset +-2048
    assign scaled_val = 15'((prod3 + 31'sd65536) >>> 17) + 15'(offset);

    always_ff @(posedge clk) begin
        if (rst) begin
            out_code <= '0;
            out_ovr  <= 1'b0;
        end else if (!scaled3) begin
            out_code <= raw3[10:1];
            out_ovr  <= raw3[0];
        end else if (scaled_val > 15'sd511) begin
            out_code <= 10'sd511;
            out_ovr  <= 1'b1;
        end else if (scaled_val < -15'sd512) begin
            out_code <= -10'sd512;
            out_ovr  <= 1'b1;
        end else begin
            out_code <= scaled_val[9:0];
            out_ovr  <= 1'b0;
        end
    end
endmodule
