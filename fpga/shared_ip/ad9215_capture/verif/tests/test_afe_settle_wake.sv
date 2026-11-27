// test_afe_settle_wake: ARM gating by the relay settle timer and the ADC wake timer.
//   - AFE write starts STATUS.AFE_SETTLING for SETTLE_CYCLES aclk cycles; an ARM in
//     that time stays in ARM_PENDING (ACQ_STATE idle) and starts when it ends
//     (measured: within a few cycles of SETTLE_CYCLES after the write)
//   - the settle timer restarts on ANY AFE write: each field (GAIN, ATTEN, K_50OHM,
//     K_ACCPL_N) and a write of the same value
//   - PDWN = 1: ADC_READY low, adc_pdwn pin high; ARM pends until PDWN = 0 + WAKE_CYCLES
//     (ADC_READY), also with both wake and settle running (the later one wins)
//   - AFE pins follow the register; the record header AFE field is the setting at ARM
//   - SETTLE_CYCLES 0: no settling
//   - FORCE_TRIG while the ARM is pending is kept: forced record once it runs
class test_afe_settle_wake extends test_base;
    function new(env e);
        super.new(e);
        name = "test_afe_settle_wake";
        timeout_us = 20000;
    endfunction

    // poll STATUS until ARM_PENDING clears; returns aclk cycles since t0
    task pending_until_start(input longint t0, output longint dt, input longint max_cycles = 40000);
        longint w;
        e.poll(A_STATUS, STATUS_ARM_PENDING_MASK, 0, max_cycles, w);
        check(w >= 0, "ARM_PENDING did not clear");
        dt = e.pins.aclk_cyc - t0;
    endtask

    task check_pins(input logic [31:0] afe);
        e.wait_aclk(3);
        check(e.pins.gain_ctl == afe[AFE_GAIN_LSB +: 2] && e.pins.k1k0 == afe[AFE_ATTEN_LSB +: 2] &&
              e.pins.k_50ohm == afe[AFE_K_50OHM_LSB] && e.pins.k_acCplBar == afe[AFE_K_ACCPL_N_LSB],
              $sformatf("AFE pins %b %b %b %b for AFE %h", e.pins.k_acCplBar, e.pins.k_50ohm, e.pins.k1k0,
                        e.pins.gain_ctl, afe));
    endtask

    // write AFE (t_wr: aclk cycle of the write), ARM, then rewrite AFE fields `rewrites`
    // times spaced `gap`; the acquisition must start SETTLE after the last write
    task settle_case(input int settle, input logic [31:0] afe0, input logic [31:0] rew[$], input int gap);
        acq_cfg      c;
        rec_exp      x;
        record       r;
        logic [31:0] s;
        longint      t_last, dt;
        info($sformatf("settle %0d, AFE %h, %0d rewrites every %0d cycles", settle, afe0, rew.size(), gap));
        e.wr(A_SETTLE_CYCLES, settle);
        c = new_cfg(16, 16);
        c.pattern = PAT_RAMP;
        configure(c);
        e.wr(A_AFE, afe0);
        t_last = e.pins.aclk_cyc;
        check_pins(afe0);
        read_status(s);
        check(s[STATUS_AFE_SETTLING_LSB] == (settle > 8), $sformatf("AFE_SETTLING after AFE write, STATUS %h", s));
        e.make_exp(c, TE_FORCED, x);      // header AFE = last value written before the start
        x.h_lo = e.mon.now();
        e.ctrl_pulse(CTRL_ARM_MASK);
        read_status(s);
        if (settle > 100)
            check(s[STATUS_ARM_PENDING_LSB] && acq_state(s) == ACQ_IDLE && s[STATUS_BUSY_LSB] == 0,
                  $sformatf("ARM while settling: STATUS %h", s));
        foreach (rew[i]) begin
            e.wait_aclk(gap);
            read_status(s);
            check(s[STATUS_ARM_PENDING_LSB], $sformatf("rewrite %0d: ARM no longer pending (STATUS %h)", i, s));
            e.wr(A_AFE, rew[i]);
            t_last = e.pins.aclk_cyc;
            check_pins(rew[i]);
        end
        if (rew.size() > 0) afe_now(x.afe);
        pending_until_start(t_last, dt);
        info($sformatf("acquisition started %0d cycles after the last AFE write (SETTLE_CYCLES %0d)", dt, settle));
        check(dt >= settle - 2 && dt <= settle + 60, $sformatf("start %0d cycles after the AFE write, SETTLE_CYCLES %0d", dt, settle));
        read_status(s);
        check(!s[STATUS_AFE_SETTLING_LSB], $sformatf("AFE_SETTLING still set, STATUS %h", s));
        x.tight = 0;
        e.wait_adc(40);
        force_trig();
        get_record(x, r);
        if (r != null && r.complete()) check_rec_regs(r);
        wait_idle("after settle record");
        expect_err(0, "no AFE_WRITE: the writes were before the start");
    endtask

    task afe_now(output bit [5:0] p);
        e.afe_pins(p);
    endtask

    task wake_case(input int wake, input int settle_too);
        acq_cfg      c;
        rec_exp      x;
        record       r;
        logic [31:0] s;
        longint      t0, dt;
        info($sformatf("wake %0d settle %0d", wake, settle_too));
        e.wr(A_WAKE_CYCLES, wake);
        e.wr(A_SETTLE_CYCLES, settle_too);
        c = new_cfg(16, 16);
        c.pattern = PAT_ADC;
        configure(c);
        e.wr(A_ADC_CTRL, ADC_CTRL_PDWN_MASK | ADC_CTRL_OFFSET_BIN_MASK);
        e.wait_aclk(3);
        check(e.pins.adc_pdwn === 1'b1, "adc_pdwn pin high");
        read_status(s);
        check(!s[STATUS_ADC_READY_LSB], $sformatf("ADC_READY with PDWN = 1, STATUS %h", s));
        e.make_exp(c, TE_FORCED, x);
        x.h_lo = e.mon.now();
        e.ctrl_pulse(CTRL_ARM_MASK);
        e.wait_aclk(500);
        read_status(s);
        check(s[STATUS_ARM_PENDING_LSB] && acq_state(s) == ACQ_IDLE, $sformatf("ARM while powered down: STATUS %h", s));
        e.wr(A_ADC_CTRL, ADC_CTRL_OFFSET_BIN_MASK);
        t0 = e.pins.aclk_cyc;
        if (settle_too > 0) e.wr(A_AFE, e.sh(A_AFE));
        pending_until_start(t0, dt);
        info($sformatf("acquisition started %0d cycles after PDWN = 0 (WAKE_CYCLES %0d, settle %0d)", dt, wake, settle_too));
        check(dt >= imax(wake, settle_too) - 2 && dt <= imax(wake, settle_too) + 60,
              $sformatf("start %0d cycles after PDWN = 0, expected ~%0d", dt, imax(wake, settle_too)));
        read_status(s);
        check(s[STATUS_ADC_READY_LSB], $sformatf("ADC_READY, STATUS %h", s));
        e.wait_adc(60);
        force_trig();
        get_record(x, r);
        wait_idle("after wake record");
    endtask

    virtual task run();
        e.adc.set_sine(0.6, 193.0e3, 0.0);
        e.sink.set_backpressure(90, 1, 4);
        settle_case(2000, 32'h05, '{}, 0);
        settle_case(1500, 32'h3F, '{32'h3E, 32'h3E, 32'h3D, 32'h31, 32'h21, 32'h01}, 700);   // each field + same value
        settle_case(3000, 32'h10, '{32'h10}, 2500);
        settle_case(0, 32'h00, '{}, 0);
        settle_case(1, 32'h2A, '{}, 0);
        // wake (BFM wakes in 2 us = 175 aclk cycles; WAKE_CYCLES >= that keeps the data valid)
        wake_case(400, 0);
        wake_case(3000, 0);
        e.wr(A_AFE, 0);
        wake_case(600, 2500);          // settle ends later than wake
        wake_case(2500, 600);          // wake ends later than settle
        e.wr(A_WAKE_CYCLES, 400);
        force_while_pending();
        e.wr(A_SETTLE_CYCLES, 20);
    endtask

    // FORCE_TRIG while the ARM is pending is kept and fires once the acquisition runs
    // (after the pre-trigger fill), without another FORCE_TRIG
    task force_while_pending();
        acq_cfg c;
        rec_exp x;
        record  r;
        info("FORCE_TRIG while the ARM is pending");
        e.wr(A_SETTLE_CYCLES, 2000);
        c = new_cfg(40, 24);
        c.pattern = PAT_RAMP;
        c.trig_src = TS_LEVEL; c.level = 30000;     // never
        configure(c);
        e.wr(A_AFE, e.sh(A_AFE));
        e.make_exp(c, TE_FORCED, x);
        e.ctrl_pulse(CTRL_ARM_MASK);
        force_trig();
        get_record(x, r, 1000);
        wait_idle("force while pending");
    endtask
endclass
