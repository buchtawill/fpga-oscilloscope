// ad9215_readout.sv: record readout (aclk domain), from the BRAM read port to AXIS.
// One pass, one AXIS packet per record:
//   start -> HDR:  16-word (32-byte) header, fields known at start
//         -> DATA: n_samples words from start_addr (wrapping mod depth)
//         -> TRL:  12-word (24-byte) trailer with min / max / OR count / sum /
//                  samples sent / status; TLAST on its last word -> done pulse.
// The statistics are accumulated on the words as they leave (TDATA = BRAM output
// register), on accepted beats only (TVALID & TREADY), so they cover exactly the
// samples sent and a stall cannot change them. They can't be kept in the adc_clk
// domain: there the record is a sliding window over the ring, and min / max can't
// be un-done when old samples drop out.
//
// BRAM read port (xpm_memory_sdpram, READ_LATENCY_B = 2): rd_en (enb) and
// rd_regce (regceb) advance a 2-stage pipeline together; when the output word is
// stalled by TREADY both hold, so TDATA is stable while TVALID & !TREADY.
//
// abort (any time while busy): no further samples are presented. A sample beat
// already presented (TVALID high) is still sent (AXIS: no withdrawing TVALID);
// then the read pipeline is flushed and the trailer follows with ABORTED = 1 and
// the actual count. An abort during the header lets the header finish (so the
// packet stays parseable), then 0 samples, then the trailer. An abort during the
// trailer does not change it (all samples were sent: COMPLETE stays 1). In every
// case done / stats_valid do not pulse (no REC_DONE, REC_* not updated).
//
// Header (little-endian, word k = bytes 2k..2k+1), see the RDL header comment:
//   0 flags {6'b0, forced, auto, decim_mode[1:0], afe[5:0]}   1 seq
//   2-3 n_samples   4-5 pre_len   6-9 timestamp   10 decim_factor
//   11 {8'h00, 4'h0, avg_log2}   12-15 reserved (0)
// Trailer:
//   0 min   1 max   2-3 OR sample count   4-7 sum   8-9 samples sent
//   10 status {13'b0, any_or, aborted, complete}   11 reserved (0)
`timescale 1ns / 1ps
module ad9215_readout
    import ad9215_capture_pkg::*;
#(
    parameter int DEPTH_LOG2 = 15
) (
    input  logic                  clk,
    input  logic                  rst,
    // control
    input  logic                  start,          // pulse, record info below valid
    input  logic                  abort,          // pulse
    output logic                  busy,
    output logic                  done,           // pulse: TLAST accepted (not aborted)
    // record info (stable from start until done)
    input  logic [DEPTH_LOG2-1:0] start_addr,
    input  logic [31:0]           n_samples,
    input  logic [31:0]           pre_len,
    input  logic [63:0]           ts,
    input  logic [15:0]           seq,
    input  logic [5:0]            afe,
    input  logic [1:0]            decim_mode,
    input  logic [15:0]           decim_factor,
    input  logic [3:0]            avg_log2,
    input  logic                  auto_trig,
    input  logic                  forced,
    // statistics = trailer values (valid from stats_valid until the next start)
    output logic                  stats_valid,    // pulse with done
    output logic signed [15:0]    st_min,
    output logic signed [15:0]    st_max,
    output logic signed [63:0]    st_sum,
    output logic [31:0]           st_ovr_cnt,
    // BRAM read port
    output logic                  rd_en,
    output logic                  rd_regce,
    output logic [DEPTH_LOG2-1:0] rd_addr,
    input  logic [15:0]           rd_data,
    // AXIS master
    output logic [15:0]           m_axis_tdata,
    output logic                  m_axis_tvalid,
    input  logic                  m_axis_tready,
    output logic                  m_axis_tlast
);
    typedef enum logic [1:0] { R_IDLE, R_HDR, R_DATA, R_TRL } rstate_e;
    rstate_e st;

    logic [32:0] rd_left;       // reads still to issue
    logic [31:0] out_left;      // data words still to send
    logic [31:0] sent;          // data words sent (accepted)
    logic [3:0]  widx;          // header / trailer word index
    logic        v1, v2;        // BRAM latch / output register hold valid data
    logic        abort_req;     // abort seen during this readout
    logic        aborted;       // samples were cut short (trailer ABORTED)

    logic ce, issue, hs, samp_hs, data_end;
    logic [15:0] hdr_w, trl_w;
    always_comb begin
        unique case (st)
            R_HDR, R_TRL: m_axis_tvalid = 1'b1;
            R_DATA:       m_axis_tvalid = v2;
            default:      m_axis_tvalid = 1'b0;
        endcase
        unique case (st)
            R_HDR:   m_axis_tdata = hdr_w;
            R_TRL:   m_axis_tdata = trl_w;
            default: m_axis_tdata = rd_data;
        endcase
        m_axis_tlast = (st == R_TRL) && (widx == 4'(TRL_WORDS - 1));
        hs           = m_axis_tvalid && m_axis_tready;
        samp_hs      = hs && (st == R_DATA);
        // the read pipeline runs ahead during the header (prefetch) and in DATA
        // advances when the output register is empty or being taken
        ce           = !v2 || (st == R_DATA && m_axis_tready);
        issue        = ce && (rd_left != 33'd0) && (st == R_HDR || st == R_DATA)
                       && !abort && !abort_req;
        rd_en        = issue;
        rd_regce     = ce;
        // leave DATA: last sample taken, or abort and no beat pending
        data_end     = (samp_hs && out_left == 32'd1) ||
                       ((abort || abort_req) && (!m_axis_tvalid || samp_hs));
    end
    assign busy = (st != R_IDLE);

    // header word from the record info (stable while busy)
    always_comb begin
        unique case (widx)
            4'd0:    hdr_w = {6'd0, forced, auto_trig, decim_mode, afe};
            4'd1:    hdr_w = seq;
            4'd2:    hdr_w = n_samples[15:0];
            4'd3:    hdr_w = n_samples[31:16];
            4'd4:    hdr_w = pre_len[15:0];
            4'd5:    hdr_w = pre_len[31:16];
            4'd6:    hdr_w = ts[15:0];
            4'd7:    hdr_w = ts[31:16];
            4'd8:    hdr_w = ts[47:32];
            4'd9:    hdr_w = ts[63:48];
            4'd10:   hdr_w = decim_factor;
            4'd11:   hdr_w = {8'h00, 4'h0, avg_log2};
            default: hdr_w = 16'h0000;
        endcase
    end
    // trailer word from the statistics (frozen in R_TRL)
    always_comb begin
        unique case (widx)
            4'd0:    trl_w = st_min;
            4'd1:    trl_w = st_max;
            4'd2:    trl_w = st_ovr_cnt[15:0];
            4'd3:    trl_w = st_ovr_cnt[31:16];
            4'd4:    trl_w = st_sum[15:0];
            4'd5:    trl_w = st_sum[31:16];
            4'd6:    trl_w = st_sum[47:32];
            4'd7:    trl_w = st_sum[63:48];
            4'd8:    trl_w = sent[15:0];
            4'd9:    trl_w = sent[31:16];
            4'd10:   trl_w = {13'd0, (st_ovr_cnt != 32'd0), aborted, !aborted};
            default: trl_w = 16'h0000;
        endcase
    end

    logic signed [15:0] samp;   // sample with the OR flag masked (as the trigger does)
    assign samp = signed'({rd_data[15:1], 1'b0});

    always_ff @(posedge clk) begin
        done        <= 1'b0;
        stats_valid <= 1'b0;
        if (rst) begin
            st        <= R_IDLE;
            rd_left   <= '0;
            out_left  <= '0;
            widx      <= '0;
            v1        <= 1'b0;
            v2        <= 1'b0;
            abort_req <= 1'b0;
            aborted   <= 1'b0;
        end else begin
            // BRAM pipeline
            if (ce) begin
                v1 <= issue;
                v2 <= v1;
            end
            if (issue) begin
                rd_addr <= rd_addr + 1'b1;
                rd_left <= rd_left - 33'd1;
            end
            if (st != R_IDLE && abort) abort_req <= 1'b1;

            // statistics: accepted sample beats only
            if (samp_hs) begin
                if (samp < st_min) st_min <= samp;
                if (samp > st_max) st_max <= samp;
                st_sum <= st_sum + 64'(samp);
                if (rd_data[0]) st_ovr_cnt <= st_ovr_cnt + 32'd1;
                sent     <= sent + 32'd1;
                out_left <= out_left - 32'd1;
            end

            unique case (st)
                R_IDLE: if (start) begin
                    st         <= R_HDR;
                    widx       <= '0;
                    rd_addr    <= start_addr;
                    rd_left    <= {1'b0, n_samples};
                    out_left   <= n_samples;
                    v1         <= 1'b0;
                    v2         <= 1'b0;
                    abort_req  <= 1'b0;
                    aborted    <= 1'b0;
                    st_min     <= 16'sh7FFE;
                    st_max     <= -16'sh8000;
                    st_sum     <= '0;
                    st_ovr_cnt <= '0;
                    sent       <= '0;
                end
                R_HDR: if (hs) begin
                    widx <= widx + 4'd1;
                    if (widx == 4'(HDR_WORDS - 1)) begin
                        widx <= '0;
                        if (abort || abort_req || out_left == 32'd0) begin
                            st      <= R_TRL;
                            aborted <= abort || abort_req;
                            rd_left <= '0;
                            v1      <= 1'b0;
                            v2      <= 1'b0;
                        end else begin
                            st <= R_DATA;
                        end
                    end
                end
                R_DATA: if (data_end) begin
                    st      <= R_TRL;
                    widx    <= '0;
                    aborted <= !(samp_hs && out_left == 32'd1);
                    rd_left <= '0;
                    v1      <= 1'b0;
                    v2      <= 1'b0;
                end
                R_TRL: if (hs) begin
                    widx <= widx + 4'd1;
                    if (m_axis_tlast) begin
                        st          <= R_IDLE;
                        widx        <= '0;
                        done        <= !(abort || abort_req);
                        stats_valid <= !(abort || abort_req);
                    end
                end
                default: st <= R_IDLE;
            endcase
        end
    end

`ifndef SYNTHESIS
    // AXIS: payload stable while TVALID & !TREADY, TVALID not withdrawn
    a_axis_stable: assert property (@(posedge clk) disable iff (rst)
        m_axis_tvalid && !m_axis_tready |=>
            m_axis_tvalid && $stable(m_axis_tdata) && $stable(m_axis_tlast));
    // TLAST only on the last trailer word, and always there
    a_tlast_only_trl: assert property (@(posedge clk) disable iff (rst)
        m_axis_tvalid && m_axis_tlast |-> st == R_TRL && widx == 4'(TRL_WORDS - 1));
    a_tlast_end: assert property (@(posedge clk) disable iff (rst)
        st == R_TRL && widx == 4'(TRL_WORDS - 1) |-> m_axis_tvalid && m_axis_tlast);
    // statistics change only on accepted sample beats (stalled beats: no change)
    a_stats_hold: assert property (@(posedge clk) disable iff (rst)
        st != R_IDLE && !(st == R_DATA && m_axis_tvalid && m_axis_tready) |=>
            $stable(st_min) && $stable(st_max) && $stable(st_sum) &&
            $stable(st_ovr_cnt) && $stable(sent));
    // never more samples than requested; complete trailer means all were sent
    a_sent_max: assert property (@(posedge clk) disable iff (rst)
        st != R_IDLE |-> sent + out_left == n_samples);
    a_complete: assert property (@(posedge clk) disable iff (rst)
        st == R_TRL && !aborted |-> sent == n_samples);
`endif
endmodule
