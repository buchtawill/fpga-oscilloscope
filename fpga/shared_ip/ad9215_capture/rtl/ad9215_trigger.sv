// ad9215_trigger.sv: trigger detector (adc_clk domain).
// `hit` is combinational for the current s_word, so the acquisition FSM can tag
// exactly the sample that crossed. Level compare uses the word with bit 0 (ovr)
// cleared, i.e. the same Q15 scale as TRIG_LEVEL.
//   rising:  re-armed after the signal goes below LEVEL-HYST, fires at >= LEVEL
//   falling: re-armed after the signal goes above LEVEL+HYST, fires at <  LEVEL
// The edge detectors track the signal even when not enabled, so an edge must be
// a fresh crossing. External trigger: rising edge of trig_in (synchronized),
// applied to the next sample.
`timescale 1ns / 1ps
module ad9215_trigger
    import ad9215_capture_pkg::*;
(
    input  logic               clk,
    input  logic               rst,
    input  logic               clear,
    input  logic [1:0]         source,
    input  logic [1:0]         slope,
    input  logic signed [15:0] level,
    input  logic [15:0]        hyst,
    input  logic               s_valid,
    input  logic [15:0]        s_word,
    input  logic               ext_in,     // synchronized to clk
    output logic               hit
);
    logic signed [16:0] s, lv, lo, hi;
    always_comb begin
        s  = 17'(signed'({s_word[15:1], 1'b0}));
        lv = 17'(level);
        lo = lv - 17'(signed'({1'b0, hyst}));
        hi = lv + 17'(signed'({1'b0, hyst}));
    end

    logic arm_r, arm_f, ext_q, ext_pend;
    logic rise, fall, lvl_hit, ext_edge;
    always_comb begin
        rise     = arm_r && (s >= lv);
        fall     = arm_f && (s <  lv);
        unique case (slope)
            SLOPE_FALL:   lvl_hit = fall;
            SLOPE_EITHER: lvl_hit = rise || fall;
            default:      lvl_hit = rise;
        endcase
        ext_edge = ext_in && !ext_q;
        unique case (source)
            TRIG_SRC_LEVEL: hit = s_valid && lvl_hit;
            TRIG_SRC_EXT:   hit = s_valid && (ext_pend || ext_edge);
            default:        hit = 1'b0;
        endcase
    end

    always_ff @(posedge clk) begin
        if (rst || clear) begin
            arm_r    <= 1'b0;
            arm_f    <= 1'b0;
            ext_q    <= 1'b1;   // no edge right after arm if trig_in is already high
            ext_pend <= 1'b0;
        end else begin
            ext_q <= ext_in;
            if (s_valid)       ext_pend <= 1'b0;
            else if (ext_edge) ext_pend <= 1'b1;
            if (s_valid) begin
                if (s < lo)    arm_r <= 1'b1;
                else if (rise) arm_r <= 1'b0;
                if (s > hi)    arm_f <= 1'b1;
                else if (fall) arm_f <= 1'b0;
            end
        end
    end
endmodule
