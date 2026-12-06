// ad9215_ctrl.sv: aclk-domain control of ad9215_capture.
//  - ADC wake timer (WAKE_CYCLES after PDWN low / reset) -> ADC_READY
//  - relay settle timer (SETTLE_CYCLES), restarted by any AFE register write
//    (swmod) and by every low-Z clamp event
//  - ARM: validated, held in ARM_PENDING until ADC_READY and not settling, then
//    the config is snapshotted and CMD_ARM sent (one handshake channel carries
//    ARM / ABORT / FORCE / RELEASE in order; priority ABORT > ARM > RELEASE > FORCE)
//  - events from adc_clk: trigger (IRQ TRIG), done (start the readout)
//  - after TLAST: REC_DONE / OVR interrupts, REC_COUNT++, CMD_RELEASE; with
//    CTRL.CONTINUOUS the ARM is re-queued (CMD_ARM from DONE = release + re-arm)
//  - ERR_STATUS, IRQ_STATUS.ERR, irq output, AFE / PDWN outputs, low-Z clamp
//    override of k_50ohm, REC_* debug registers, live config for adc_clk
`timescale 1ns / 1ps
module ad9215_ctrl
    import ad9215_capture_pkg::*;
    import ad9215_capture_regs_pkg::*;
#(
    parameter int   DEPTH_LOG2 = 15,
    parameter logic K_50OHM_ON = 1'b1
) (
    input  logic                     clk,
    input  logic                     rst,
    // register block
    input  ad9215_capture_regs__out_t hwif_out,
    output ad9215_capture_regs__in_t  hwif_in,
    // command channel to adc_clk
    output logic                     cmd_valid,
    output cmd_t                     cmd,
    input  logic                     cmd_ready,
    // live config channel to adc_clk (sent continuously)
    output live_cfg_t                live_cfg,
    // from adc_clk
    input  logic                     state_valid,
    input  logic [2:0]               state_in,
    input  logic                     evt_valid,
    input  evt_t                     evt,
    input  logic                     lowz_fire,      // pulse
    // readout
    output logic                     ro_start,
    output logic                     ro_abort,
    input  logic                     ro_busy,
    input  logic                     ro_done,
    output logic [DEPTH_LOG2-1:0]    ro_start_addr,
    output logic [31:0]              ro_n_samples,
    output logic [31:0]              ro_pre_len,
    output logic [63:0]              ro_ts,
    output logic [15:0]              ro_seq,
    output logic [5:0]               ro_afe,
    output logic [1:0]               ro_decim_mode,
    output logic [15:0]              ro_decim_factor,
    output logic [3:0]               ro_avg_log2,
    output logic                     ro_auto_trig,
    output logic                     ro_forced,
    input  logic                     ro_stats_valid,
    input  logic signed [15:0]       ro_min,
    input  logic signed [15:0]       ro_max,
    input  logic [31:0]              ro_ovr_cnt,
    // outputs
    output logic                     irq,
    output logic [1:0]               gain_ctl,
    output logic [1:0]               k1k0,
    output logic                     k_50ohm,
    output logic                     k_acCplBar,
    output logic                     adc_pdwn
);
    localparam logic [32:0] DEPTH = 33'd1 << DEPTH_LOG2;

    // ------------------------------------------------------------ config checks
    logic cfg_ok, decim_ok;
    always_comb begin
        cfg_ok   = (hwif_out.POST_LEN.NUM_SAMPLES.value != 32'd0) &&
                   ({1'b0, hwif_out.PRE_LEN.NUM_SAMPLES.value} +
                    {1'b0, hwif_out.POST_LEN.NUM_SAMPLES.value} <= DEPTH);
        decim_ok = (hwif_out.DECIM.DECIM_MODE.value != 2'd3) &&
                   !(hwif_out.DECIM.DECIM_MODE.value == DECIM_PEAK &&
                     hwif_out.DECIM.DECIM_FACTOR.value < 16'd2) &&
                   (hwif_out.DECIM.AVG_COUNT_LOG2.value <= 4'd10);
    end

    // ------------------------------------------------------------ AFE / ADC outputs
    logic clamp_on;
    assign clamp_on = hwif_out.ERR_STATUS.LOWZ_CLAMP.value;
    logic k50_pin;
    // K_50OHM_ON is the k_50ohm pin level that engages the 50 ohm termination.
    // Not verified against the schematic yet: check before enabling the clamp.
    assign k50_pin = clamp_on ? K_50OHM_ON : hwif_out.AFE.K_50OHM.value;
    always_ff @(posedge clk) begin
        if (rst) begin
            gain_ctl   <= '0;
            k1k0       <= '0;
            k_50ohm    <= 1'b0;
            k_acCplBar <= 1'b0;
            adc_pdwn   <= 1'b0;
        end else begin
            gain_ctl   <= hwif_out.AFE.GAIN.value;
            k1k0       <= hwif_out.AFE.ATTEN.value;
            k_50ohm    <= k50_pin;
            k_acCplBar <= hwif_out.AFE.K_ACCPL_N.value;
            adc_pdwn   <= hwif_out.ADC_CTRL.PDWN.value;
        end
    end
    logic [5:0] afe_now;    // pin states (k_50ohm as driven, i.e. with the clamp)
    assign afe_now = {hwif_out.AFE.K_ACCPL_N.value, k50_pin,
                      hwif_out.AFE.ATTEN.value, hwif_out.AFE.GAIN.value};

    // ------------------------------------------------------------ wake / settle timers
    logic [31:0] wake_cnt, settle_cnt;
    logic        wake_load, adc_ready, settling, afe_wr;
    assign afe_wr = hwif_out.AFE.GAIN.swmod | hwif_out.AFE.ATTEN.swmod |
                    hwif_out.AFE.K_50OHM.swmod | hwif_out.AFE.K_ACCPL_N.swmod;
    always_ff @(posedge clk) begin
        if (rst) begin
            wake_cnt   <= '0;
            wake_load  <= 1'b1;
            settle_cnt <= '0;
        end else begin
            wake_load <= 1'b0;
            if (hwif_out.ADC_CTRL.PDWN.value || wake_load)
                wake_cnt <= hwif_out.WAKE_CYCLES.ACLK_CYCLES.value;
            else if (wake_cnt != 32'd0)
                wake_cnt <= wake_cnt - 32'd1;
            if (afe_wr || lowz_fire)
                settle_cnt <= hwif_out.SETTLE_CYCLES.ACLK_CYCLES.value;
            else if (settle_cnt != 32'd0)
                settle_cnt <= settle_cnt - 32'd1;
        end
    end
    assign adc_ready = !hwif_out.ADC_CTRL.PDWN.value && !wake_load && (wake_cnt == 32'd0);
    assign settling  = (settle_cnt != 32'd0);

    // ------------------------------------------------------------ acquisition control
    typedef enum logic [1:0] { C_IDLE, C_ARMED, C_READOUT } cstate_e;
    cstate_e     cst;
    logic        arm_pending, abort_pend, release_pend, force_pend;
    logic [3:0]  acq_id;
    logic [31:0] rec_count;
    logic [2:0]  acq_state;

    // per-record info latched at CMD_ARM
    logic [5:0]  info_afe;
    logic [1:0]  info_decim_mode;
    logic [15:0] info_decim_factor;
    logic [3:0]  info_avg_log2;
    logic [31:0] info_pre_len, info_n;

    acq_cfg_t cfg_now;
    always_comb begin
        cfg_now.pre_len        = hwif_out.PRE_LEN.NUM_SAMPLES.value;
        cfg_now.post_len       = hwif_out.POST_LEN.NUM_SAMPLES.value;
        cfg_now.holdoff        = hwif_out.HOLDOFF.NUM_SAMPLES.value;
        cfg_now.auto_timeout   = hwif_out.AUTO_TIMEOUT.NUM_SAMPLES.value;
        cfg_now.auto_en        = hwif_out.TRIG_CFG.AUTO.value;
        cfg_now.decim_mode     = hwif_out.DECIM.DECIM_MODE.value;
        cfg_now.avg_count_log2 = hwif_out.DECIM.AVG_COUNT_LOG2.value;
        cfg_now.decim_factor   = hwif_out.DECIM.DECIM_FACTOR.value;
        cfg_now.trig_source    = hwif_out.TRIG_CFG.SOURCE.value;
        cfg_now.trig_slope     = hwif_out.TRIG_CFG.SLOPE.value;
        cfg_now.trig_level     = hwif_out.TRIG_LEVEL.LEVEL_Q15.value;
        cfg_now.trig_hyst      = hwif_out.TRIG_LEVEL.HYSTERESIS_Q15.value;
    end

    // command selection (combinational from the pending flags)
    logic arm_eligible, send_abort, send_arm, send_release, send_force;
    always_comb begin
        arm_eligible = arm_pending && adc_ready && !settling;
        send_abort   = abort_pend;
        send_arm     = !send_abort && arm_eligible && cfg_ok && decim_ok;
        send_release = !send_abort && !send_arm && release_pend;
        send_force   = !send_abort && !send_arm && !send_release && force_pend && (cst == C_ARMED);
        cmd_valid    = send_abort || send_arm || send_release || send_force;
        cmd.cmd      = send_abort ? CMD_ABORT : send_arm ? CMD_ARM : send_release ? CMD_RELEASE : CMD_FORCE;
        cmd.seq      = send_arm ? acq_id + 4'd1 : acq_id;
        cmd.cfg      = cfg_now;
    end
    logic cmd_sent;
    assign cmd_sent = cmd_valid && cmd_ready;

    logic evt_ok;
    assign evt_ok = evt_valid && (cst == C_ARMED) && (evt.seq == acq_id);

    // error / interrupt sources (1-cycle hwset pulses)
    logic err_cfg, err_decim, err_arm_busy, err_afe, irq_trig, irq_done, irq_ovr;

    always_ff @(posedge clk) begin
        err_cfg      <= 1'b0;
        err_decim    <= 1'b0;
        err_arm_busy <= 1'b0;
        err_afe      <= 1'b0;
        irq_trig     <= 1'b0;
        irq_done     <= 1'b0;
        irq_ovr      <= 1'b0;
        ro_start     <= 1'b0;
        ro_abort     <= 1'b0;
        if (rst) begin
            cst          <= C_IDLE;
            arm_pending  <= 1'b0;
            abort_pend   <= 1'b0;
            release_pend <= 1'b0;
            force_pend   <= 1'b0;
            acq_id       <= '0;
            rec_count    <= '0;
            acq_state    <= ACQ_IDLE;
        end else begin
            if (state_valid) acq_state <= state_in;

            // ---- command sent
            if (cmd_sent) begin
                if (send_abort)   abort_pend   <= 1'b0;
                if (send_release) release_pend <= 1'b0;
                if (send_force)   force_pend   <= 1'b0;
                if (send_arm) begin
                    arm_pending       <= 1'b0;
                    release_pend      <= 1'b0;     // ARM from DONE releases the ring
                    acq_id            <= acq_id + 4'd1;
                    cst               <= C_ARMED;
                    info_afe          <= afe_now;
                    info_decim_mode   <= cfg_now.decim_mode;
                    info_decim_factor <= cfg_now.decim_factor;
                    info_avg_log2     <= cfg_now.avg_count_log2;
                    info_pre_len      <= cfg_now.pre_len;
                    info_n            <= cfg_now.pre_len + cfg_now.post_len;
                end
            end
            // ---- pending ARM whose config became invalid: reject at snapshot time
            if (!send_abort && arm_eligible && !(cfg_ok && decim_ok)) begin
                arm_pending <= 1'b0;
                force_pend  <= 1'b0;
                err_cfg     <= !cfg_ok;
                err_decim   <= !decim_ok;
            end

            // ---- events from adc_clk
            if (evt_ok) begin
                force_pend <= 1'b0;     // the record has its trigger
                if (!evt.is_done) begin
                    irq_trig <= 1'b1;
                end else begin
                    cst           <= C_READOUT;
                    ro_start      <= 1'b1;
                    ro_start_addr <= evt.start_addr[DEPTH_LOG2-1:0];
                    ro_ts         <= evt.ts;
                    ro_auto_trig  <= evt.auto_trig;
                    ro_forced     <= evt.forced;
                    ro_seq        <= rec_count[15:0];
                    ro_n_samples  <= info_n;
                    ro_pre_len    <= info_pre_len;
                    ro_afe        <= info_afe;
                    ro_decim_mode <= info_decim_mode;
                    ro_decim_factor <= info_decim_factor;
                    ro_avg_log2   <= info_avg_log2;
                end
            end

            // ---- readout finished
            if (cst == C_READOUT && ro_done) begin
                cst          <= C_IDLE;
                irq_done     <= 1'b1;
                irq_ovr      <= (ro_ovr_cnt != 32'd0);
                rec_count    <= rec_count + 32'd1;
                release_pend <= 1'b1;
                if (hwif_out.CTRL.CONTINUOUS.value) arm_pending <= 1'b1;
            end else if (cst == C_READOUT && !ro_busy && !ro_start) begin
                cst <= C_IDLE;      // aborted readout has ended
            end

            // ---- software: FORCE_TRIG
            if (hwif_out.CTRL.FORCE_TRIG.value && (arm_pending || cst == C_ARMED))
                force_pend <= 1'b1;

            // ---- software: ARM
            if (hwif_out.CTRL.ARM.value) begin
                if (arm_pending || cst != C_IDLE) err_arm_busy <= 1'b1;
                else if (!cfg_ok)                 err_cfg      <= 1'b1;
                else if (!decim_ok)               err_decim    <= 1'b1;
                else                              arm_pending  <= 1'b1;
            end

            // ---- AFE written during an acquisition
            if (afe_wr && cst == C_ARMED) err_afe <= 1'b1;

            // ---- software: ABORT (wins over everything above)
            if (hwif_out.CTRL.ABORT.value) begin
                abort_pend   <= 1'b1;
                arm_pending  <= 1'b0;
                release_pend <= 1'b0;
                force_pend   <= 1'b0;
                if (cst == C_ARMED) cst <= C_IDLE;
                if (cst == C_READOUT) ro_abort <= 1'b1;
                // a done event in this very cycle must not start a readout
                if (evt_ok && evt.is_done) begin
                    cst      <= C_IDLE;
                    ro_start <= 1'b0;
                end
            end
        end
    end

    // ------------------------------------------------------------ live config
    always_comb begin
        live_cfg.offset_bin     = hwif_out.ADC_CTRL.OFFSET_BIN.value;
        live_cfg.test_pattern   = hwif_out.TEST_CTRL.PATTERN_SELECT.value;
        live_cfg.test_phase_inc = hwif_out.TEST_PHASE_INC.PHASE_INCREMENT.value;
        live_cfg.test_amplitude = hwif_out.TEST_AMPLITUDE.PEAK_AMPLITUDE_CODES.value;
        live_cfg.test_offset    = hwif_out.TEST_DC.OFFSET_CODES.value;
        live_cfg.test_constant  = hwif_out.TEST_DC.CONSTANT_CODE.value;
        live_cfg.test_p2p       = hwif_out.TEST_P2P.PEAK_TO_PEAK_CODES.value;
        live_cfg.test_duty      = hwif_out.TEST_DUTY.HIGH_FRACTION_Q16.value;
        live_cfg.lowz_en        = hwif_out.CTRL.OHSHIT_LOWZ_CLAMP.value;
        live_cfg.lowz_count     = hwif_out.LOWZ_CLAMP_OR_COUNT.NUM_OR_SAMPLES.value;
    end

    // ------------------------------------------------------------ REC_* registers
    // Updated at the end of each complete readout (ro_stats_valid pulses with
    // ro_done); min / max / OR count are the values sent in the record trailer.
    logic [31:0] rec_len, rec_ovr;
    logic [63:0] rec_ts;
    logic [5:0]  rec_afe;
    logic        rec_auto, rec_forced;
    logic [1:0]  rec_dmode;
    logic [15:0] rec_min, rec_max;
    always_ff @(posedge clk) begin
        if (rst) begin
            rec_len    <= '0;
            rec_ovr    <= '0;
            rec_ts     <= '0;
            rec_afe    <= '0;
            rec_auto   <= 1'b0;
            rec_forced <= 1'b0;
            rec_dmode  <= '0;
            rec_min    <= '0;
            rec_max    <= '0;
        end else if (ro_stats_valid) begin
            rec_len    <= ro_n_samples;
            rec_ovr    <= ro_ovr_cnt;
            rec_ts     <= ro_ts;
            rec_afe    <= ro_afe;
            rec_auto   <= ro_auto_trig;
            rec_forced <= ro_forced;
            rec_dmode  <= ro_decim_mode;
            rec_min    <= ro_min;
            rec_max    <= ro_max;
        end
    end

    // ------------------------------------------------------------ hwif_in
    logic err_any;
    assign err_any = hwif_out.ERR_STATUS.CFG.value | hwif_out.ERR_STATUS.DECIM_CFG.value |
                     hwif_out.ERR_STATUS.ARM_BUSY.value | hwif_out.ERR_STATUS.AFE_WRITE.value |
                     hwif_out.ERR_STATUS.LOWZ_CLAMP.value;
    always_comb begin
        hwif_in.PARAMS.DEPTH_LOG2.next     = 5'(DEPTH_LOG2);
        hwif_in.STATUS.ACQ_STATE.next      = acq_state;
        hwif_in.STATUS.ADC_READY.next      = adc_ready;
        hwif_in.STATUS.AFE_SETTLING.next   = settling;
        hwif_in.STATUS.ARM_PENDING.next    = arm_pending;
        hwif_in.STATUS.BUSY.next           = (cst != C_IDLE);
        hwif_in.IRQ_STATUS.REC_DONE.hwset  = irq_done;
        hwif_in.IRQ_STATUS.TRIG.hwset      = irq_trig;
        hwif_in.IRQ_STATUS.OVR.hwset       = irq_ovr;
        hwif_in.IRQ_STATUS.ERR.next        = err_any;
        hwif_in.ERR_STATUS.CFG.hwset       = err_cfg;
        hwif_in.ERR_STATUS.DECIM_CFG.hwset = err_decim;
        hwif_in.ERR_STATUS.ARM_BUSY.hwset  = err_arm_busy;
        hwif_in.ERR_STATUS.AFE_WRITE.hwset = err_afe;
        hwif_in.ERR_STATUS.LOWZ_CLAMP.hwset = lowz_fire;
        hwif_in.REC_LEN.NUM_SAMPLES.next   = rec_len;
        hwif_in.REC_TS_LO.TIMESTAMP.next   = rec_ts[31:0];
        hwif_in.REC_TS_HI.TIMESTAMP.next   = rec_ts[63:32];
        hwif_in.REC_INFO.AFE.next          = rec_afe;
        hwif_in.REC_INFO.AUTO_TRIG.next    = rec_auto;
        hwif_in.REC_INFO.FORCED.next       = rec_forced;
        hwif_in.REC_INFO.DECIM_MODE.next   = rec_dmode;
        hwif_in.REC_MINMAX.MIN.next        = rec_min;
        hwif_in.REC_MINMAX.MAX.next        = rec_max;
        hwif_in.REC_OVR_COUNT.NUM_OR_SAMPLES.next = rec_ovr;
        hwif_in.REC_COUNT.NUM_RECORDS.next = rec_count;
    end

    // ------------------------------------------------------------ interrupt
    always_ff @(posedge clk) begin
        if (rst) irq <= 1'b0;
        else irq <= (hwif_out.IRQ_STATUS.REC_DONE.value & hwif_out.IRQ_ENABLE.REC_DONE.value) |
                    (hwif_out.IRQ_STATUS.TRIG.value     & hwif_out.IRQ_ENABLE.TRIG.value) |
                    (hwif_out.IRQ_STATUS.OVR.value      & hwif_out.IRQ_ENABLE.OVR.value) |
                    (err_any                            & hwif_out.IRQ_ENABLE.ERR.value);
    end
endmodule
