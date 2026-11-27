// ad9215_acq.sv: acquisition FSM and ring-buffer writer (adc_clk domain).
//   IDLE -> FILL (PRE_LEN samples, triggers ignored) -> WAIT_FOR_TRIGGER (ring
//   wraps; triggers accepted after HOLDOFF samples) -> POST (POST_LEN samples,
//   trigger sample included) -> DONE (no writes; record frozen until the readout
//   sends CMD_RELEASE -> IDLE, or CMD_ARM -> FILL for continuous mode).
//   CMD_ABORT -> IDLE from any state.
// Trigger (WAIT_FOR_TRIGGER, once per record, on a decimated sample):
//   force | level/ext hit (after holdoff) | auto & AUTO_TIMEOUT samples in WAIT.
//   FORCE received in FILL is remembered and fires on the first WAIT sample;
//   force ignores holdoff.
// Events to aclk: trigger (for IRQ TRIG) and done (start address, timestamp,
// flags), sent in that order over one handshake. ts is a free-running 64-bit
// adc_clk counter, sampled in the cycle the trigger sample is written.
`timescale 1ns / 1ps
module ad9215_acq
    import ad9215_capture_pkg::*;
#(
    parameter int DEPTH_LOG2 = 15
) (
    input  logic                  clk,
    input  logic                  rst,
    // commands from aclk
    input  logic                  cmd_valid,      // 1-cycle pulse
    input  cmd_t                  cmd,
    // config latched at arm (to decimator / trigger)
    output acq_cfg_t              cfg_q,
    output logic                  dsp_clear,      // decimator / trigger restart
    // decimated stream
    input  logic                  s_valid,
    input  logic [15:0]           s_word,
    input  logic                  trig_hit,       // level / ext hit for s_word
    // ring write port
    output logic                  wr_en,
    output logic [DEPTH_LOG2-1:0] wr_addr,
    output logic [15:0]           wr_data,
    // state / events to aclk
    output acq_state_e            state,
    output logic                  evt_valid,
    output evt_t                  evt,
    input  logic                  evt_ready
);
    logic [3:0]  seq_q;
    logic [31:0] fill_cnt, post_cnt, wait_cnt;
    logic        force_pend;
    logic [63:0] ts_cnt;
    logic [1:0]  clr_sr;
    logic        trig_pend, done_pend;
    logic [DEPTH_LOG2-1:0] start_q;
    logic [63:0] ts_q;
    logic        auto_q, forced_q;

    // Decimator output is ignored while dsp_clear is active: the word presented in the
    // cycle after CMD_ARM was computed before the restart (old window / config) and must
    // not be written or trigger (the decimator / trigger restart with the clear).
    logic s_ok;
    assign s_ok = s_valid && !dsp_clear;

    // trigger decision for the current sample
    logic holdoff_ok, auto_hit, trig_now, in_write;
    always_comb begin
        holdoff_ok = (wait_cnt >= cfg_q.holdoff);
        auto_hit   = cfg_q.auto_en && (wait_cnt >= cfg_q.auto_timeout) && holdoff_ok;
        trig_now   = (state == ACQ_WAIT_FOR_TRIGGER) && s_ok &&
                     (force_pend || (holdoff_ok && trig_hit) || auto_hit);
        in_write   = (state == ACQ_FILL) || (state == ACQ_WAIT_FOR_TRIGGER) || (state == ACQ_POST);
    end

    assign wr_en     = in_write && s_ok;
    assign wr_data   = s_word;
    assign dsp_clear = |clr_sr;

    always_ff @(posedge clk) begin
        if (rst) ts_cnt <= '0;
        else     ts_cnt <= ts_cnt + 64'd1;
    end

    always_ff @(posedge clk) begin
        clr_sr <= {clr_sr[0], 1'b0};
        if (rst) begin
            state      <= ACQ_IDLE;
            wr_addr    <= '0;
            seq_q      <= '0;
            force_pend <= 1'b0;
            trig_pend  <= 1'b0;
            done_pend  <= 1'b0;
            clr_sr     <= '0;
            fill_cnt   <= '0;
            post_cnt   <= '0;
            wait_cnt   <= '0;
        end else begin
            // ------------------------------------------------ sample processing
            if (wr_en) wr_addr <= wr_addr + 1'b1;
            unique case (state)
                ACQ_FILL: if (s_ok) begin
                    fill_cnt <= fill_cnt + 32'd1;
                    if (fill_cnt + 32'd1 >= cfg_q.pre_len) state <= ACQ_WAIT_FOR_TRIGGER;
                end
                ACQ_WAIT_FOR_TRIGGER: if (s_ok) begin
                    if (wait_cnt != 32'hFFFF_FFFF) wait_cnt <= wait_cnt + 32'd1;
                    if (trig_now) begin
                        start_q    <= wr_addr - cfg_q.pre_len[DEPTH_LOG2-1:0];
                        ts_q       <= ts_cnt;
                        forced_q   <= force_pend && !(holdoff_ok && trig_hit);
                        auto_q     <= !force_pend && !(holdoff_ok && trig_hit);
                        force_pend <= 1'b0;
                        trig_pend  <= 1'b1;
                        post_cnt   <= 32'd1;
                        state      <= (cfg_q.post_len <= 32'd1) ? ACQ_DONE : ACQ_POST;
                        done_pend  <= (cfg_q.post_len <= 32'd1);
                    end
                end
                ACQ_POST: if (s_ok) begin
                    post_cnt <= post_cnt + 32'd1;
                    if (post_cnt + 32'd1 >= cfg_q.post_len) begin
                        state     <= ACQ_DONE;
                        done_pend <= 1'b1;
                    end
                end
                default: ;
            endcase

            // ------------------------------------------------ event sender
            if (evt_ready) begin
                if (trig_pend)      trig_pend <= 1'b0;
                else if (done_pend) done_pend <= 1'b0;
            end

            // ------------------------------------------------ commands (win over the above)
            if (cmd_valid) begin
                unique case (cmd.cmd)
                    CMD_ARM: if (state == ACQ_IDLE || state == ACQ_DONE) begin
                        cfg_q      <= cmd.cfg;
                        seq_q      <= cmd.seq;
                        clr_sr     <= 2'b11;
                        fill_cnt   <= '0;
                        wait_cnt   <= '0;
                        force_pend <= 1'b0;
                        trig_pend  <= 1'b0;
                        done_pend  <= 1'b0;
                        state      <= (cmd.cfg.pre_len == 32'd0) ? ACQ_WAIT_FOR_TRIGGER : ACQ_FILL;
                    end
                    CMD_ABORT: begin
                        state      <= ACQ_IDLE;
                        force_pend <= 1'b0;
                        trig_pend  <= 1'b0;
                        done_pend  <= 1'b0;
                    end
                    CMD_FORCE: if (state == ACQ_FILL || state == ACQ_WAIT_FOR_TRIGGER)
                        force_pend <= 1'b1;
                    CMD_RELEASE: if (state == ACQ_DONE) state <= ACQ_IDLE;
                    default: ;
                endcase
            end
        end
    end

    // events: trigger first, then done (done can never be pending before trigger is sent
    // unless both are pending, and trigger has priority)
    assign evt_valid      = trig_pend || done_pend;
    assign evt.is_done    = !trig_pend;
    assign evt.seq        = seq_q;
    assign evt.start_addr = 32'(start_q);
    assign evt.ts         = ts_q;
    assign evt.auto_trig  = auto_q;
    assign evt.forced     = forced_q;

`ifndef SYNTHESIS
    // no ring writes while the record is frozen
    a_no_write_in_done: assert property (@(posedge clk) disable iff (rst)
        state == ACQ_DONE |-> !wr_en);
    a_state_legal: assert property (@(posedge clk) disable iff (rst)
        state inside {ACQ_IDLE, ACQ_FILL, ACQ_WAIT_FOR_TRIGGER, ACQ_POST, ACQ_DONE});
`endif
endmodule
