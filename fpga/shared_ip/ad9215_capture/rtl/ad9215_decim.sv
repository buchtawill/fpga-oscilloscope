// ad9215_decim.sv: decimator (adc_clk domain).
// Output word: {sample[14:0], ovr}. sample is signed Q15-style: a 10-bit code c
// sits in [15:6] (c <<< 5 in the 15-bit field), so full scale is at the same
// place in every mode. ovr is the OR of the overrange flags over the window.
//   DECIM_SAMPLE: window = max(DECIM_FACTOR,1); emits the last sample of each window
//   DECIM_AVG:    window = 2^n, n = AVG_COUNT_LOG2 (clamped to 10). 20-bit signed
//                 accumulator (1024 * -512 fits). Normalized to the same scale as a
//                 single sample: n <= 5: acc <<< (5-n) (exact, the extra bits fill
//                 [5:1]); n > 5: acc >>> (n-5) rounded half up; then saturated to
//                 15 bits.
//   DECIM_PEAK:   window = max(DECIM_FACTOR,2); emits min then max (2 words/window,
//                 max one cycle after min)
// Reserved mode 3 behaves like DECIM_SAMPLE (ARM rejects it anyway).
// `clear` restarts the window (used at arm). Config must be static otherwise
// (it comes from the snapshot taken at arm). Output is registered: out_valid is
// 1 cycle after the last input sample of a window (2 cycles in DECIM_AVG).
`timescale 1ns / 1ps
module ad9215_decim
    import ad9215_capture_pkg::*;
(
    input  logic              clk,
    input  logic              rst,
    input  logic              clear,
    input  logic [1:0]        mode,
    input  logic [15:0]       decim_factor,
    input  logic [3:0]        avg_count_log2,
    input  logic signed [9:0] in_code,
    input  logic              in_ovr,
    output logic              out_valid,
    output logic [15:0]       out_word
);
    // window length - 1, registered (config is static; hold `clear` for >= 2
    // cycles after a config change so win_last is current when counting starts)
    logic [3:0]  sh;
    logic [15:0] win_last;
    assign sh = (avg_count_log2 > 4'd10) ? 4'd10 : avg_count_log2;
    always_ff @(posedge clk) begin
        unique case (mode)
            DECIM_AVG:  win_last <= (16'd1 << sh) - 16'd1;
            DECIM_PEAK: win_last <= (decim_factor < 16'd2) ? 16'd1 : decim_factor - 16'd1;
            default:    win_last <= (decim_factor == 16'd0) ? 16'd0 : decim_factor - 16'd1;
        endcase
    end

    logic [15:0]        cnt;
    logic signed [19:0] acc;            // sum of up to 1024 10-bit samples
    logic signed [9:0]  mn, mx;
    logic               ovr_acc;
    logic               pend_max;       // peak mode: max word goes out next cycle
    logic [15:0]        max_word;
    logic               pend_avg;       // average mode: normalized word goes out next cycle
    logic signed [19:0] avg_acc;
    logic               avg_ovr;

    // window values including the current sample
    logic signed [19:0] acc_w;
    logic signed [9:0]  mn_w, mx_w;
    logic               ovr_w, last;
    always_comb begin
        acc_w = acc + 20'(in_code);
        mn_w  = (in_code < mn) ? in_code : mn;
        mx_w  = (in_code > mx) ? in_code : mx;
        ovr_w = ovr_acc | in_ovr;
        last  = (cnt >= win_last);
    end

    // average normalization (see header)
    function automatic logic signed [14:0] avg_norm(input logic signed [19:0] a, input logic [3:0] n);
        logic signed [20:0] r;
        if (n <= 4'd5) begin
            r = 21'(a) <<< (5 - n);
        end else begin
            r = (21'(a) + (21'sd1 <<< (n - 6))) >>> (n - 5);
        end
        if (r > 21'sd16383)       return 15'sd16383;
        else if (r < -21'sd16384) return -15'sd16384;
        else                      return r[14:0];
    endfunction

    always_ff @(posedge clk) begin
        out_valid <= 1'b0;
        if (rst || clear) begin
            cnt      <= '0;
            acc      <= '0;
            mn       <= 10'sd511;
            mx       <= -10'sd512;
            ovr_acc  <= 1'b0;
            pend_max <= 1'b0;
            pend_avg <= 1'b0;
        end else begin
            pend_max <= 1'b0;
            pend_avg <= 1'b0;
            if (pend_max) begin
                out_valid <= 1'b1;
                out_word  <= max_word;
            end
            if (pend_avg) begin
                out_valid <= 1'b1;
                out_word  <= {avg_norm(avg_acc, sh), avg_ovr};
            end
            if (last) begin
                cnt       <= '0;
                acc       <= '0;
                mn        <= 10'sd511;
                mx        <= -10'sd512;
                ovr_acc   <= 1'b0;
                unique case (mode)
                    DECIM_AVG: begin            // normalize next cycle (timing)
                        avg_acc  <= acc_w;
                        avg_ovr  <= ovr_w;
                        pend_avg <= 1'b1;
                    end
                    DECIM_PEAK: begin
                        out_valid <= 1'b1;
                        out_word  <= {mn_w, 5'd0, ovr_w};
                        max_word  <= {mx_w, 5'd0, ovr_w};
                        pend_max  <= 1'b1;
                    end
                    default: begin
                        out_valid <= 1'b1;
                        out_word  <= {in_code, 5'd0, ovr_w};
                    end
                endcase
            end else begin
                cnt     <= cnt + 16'd1;
                acc     <= acc_w;
                mn      <= mn_w;
                mx      <= mx_w;
                ovr_acc <= ovr_w;
            end
        end
    end
endmodule
