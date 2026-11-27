// test_trigger_level: level trigger on the decimated stream (TRIG_CFG.SOURCE = level).
//   1. BFM sine, every slope (rise / fall / either) x levels x hysteresis: TE_LEVEL,
//      the ref model replays the trigger rules from every possible arm point (tight
//      check: the record's trigger is the FIRST eligible crossing after the arm).
//   2. No false trigger on the first sample: input already past the level at ARM
//      (pre_len 0) must not fire; it fires only after a real crossing.
//   3. Hysteresis: dipping below the level but not below LEVEL - HYST does not
//      re-arm (no trigger); going below LEVEL - HYST and back up does. Same for
//      falling with LEVEL + HYST.
//   4. Holdoff: HOLDOFF samples after the pre-trigger fill are ignored (tight check).
//   5. Random level configs with decimation (sample / average / peak), ADC and
//      triangle test source.
//   6. Exact PRE_LEN / HOLDOFF boundaries: a crossing on EVERY decimated word (BFM
//      square at fs/32, DECIM_FACTOR 16, either slope) and the arm point known to a
//      fraction of a window (calibrated with a FORCE during FILL, which fires on the
//      first WAIT word, so the record starts at the arm): the trigger must be at
//      exactly wait word HOLDOFF (an off-by-one in FILL or HOLDOFF fails the replay).
class test_trigger_level extends test_base;
    function new(env e);
        super.new(e);
        name = "test_trigger_level";
        timeout_us = 40000;
    endfunction

    // DC input level in Q15 units of the sample word
    task dc_q15(input int q);
        e.adc.set_dc(code_v(real'(q) / 64.0));
    endtask

    task sine_rec(input int slope, input int level, input int hyst, input int holdoff = 0,
                  input int pre = 64, input int post = 64);
        acq_cfg c;
        record  r;
        c = new_cfg(pre, post);
        c.trig_src = TS_LEVEL;
        c.slope    = slope;
        c.level    = level;
        c.hyst     = hyst;
        c.holdoff  = holdoff;
        info($sformatf("sine: slope %0d level %0d hyst %0d holdoff %0d", slope, level, hyst, holdoff));
        arm_and_get_record(c, TE_LEVEL, r, -1, 2000);
        if (r != null) check(r.complete(), "record complete");
        wait_idle("after record");
    endtask

    // directed DC sequence: start at q0 (arm there), then step through qs[]; the record
    // must come only after the last step (expect_at = index of the step that fires)
    task dc_seq(input int slope, input int level, input int hyst, input int q0, input int qs[$],
                input int fire_at);
        acq_cfg c;
        rec_exp x;
        record  r;
        c = new_cfg(0, 32);
        c.trig_src = TS_LEVEL;
        c.slope    = slope;
        c.level    = level;
        c.hyst     = hyst;
        info($sformatf("dc: slope %0d level %0d hyst %0d start %0d steps %p fire at step %0d", slope, level, hyst, q0, qs, fire_at));
        dc_q15(q0);
        e.wait_adc(30);
        configure(c);
        arm(c, TE_LEVEL, x);
        expect_no_packet(20, "input past the level at ARM");
        foreach (qs[i]) begin
            dc_q15(qs[i]);
            e.wait_adc(40);
            if (i < fire_at)
                expect_no_packet(10, $sformatf("after step %0d (%0d)", i, qs[i]));
        end
        get_record(x, r, 2000);
        if (r != null) begin
            check(r.complete() && !r.forced() && !r.auto_trig(), $sformatf("level record %s", r.sprint()));
            check(r.smp.size() > 0 && sval(r.smp[0]) inside {[qs[fire_at] - 200 : qs[fire_at] + 200]},
                  $sformatf("trigger sample %0d, step value %0d", (r.smp.size() > 0) ? sval(r.smp[0]) : 0, qs[fire_at]));
        end
        wait_idle("after dc record");
    endtask

    // arm point (adc_monitor index of the first full-rate sample after the arm) minus
    // the monitor index when the ARM write returned (AXI-Lite delays off)
    longint off_lo = 1 << 30, off_hi = -(1 << 30);

    task calib_arm(input acq_cfg c0);
        acq_cfg c;
        rec_exp x;
        record  r;
        longint t;
        c = c0.copy();
        c.pre_len  = 24;
        c.post_len = 8;
        c.holdoff  = 0;
        c.trig_src = TS_SW;
        configure(c);
        e.make_exp(c, TE_FORCED, x);
        x.h_lo = e.mon.now();
        e.ctrl_pulse(CTRL_ARM_MASK);
        t = e.mon.now();
        x.h_hi = t + 40;
        force_trig();                   // during FILL (24 x 16 samples): first WAIT word
        get_record(x, r);
        wait_idle("calibration");
        if (r == null || !r.aligned || !r.unique_c) begin
            check(0, "arm calibration record not aligned");
            return;
        end
        if (r.c - t < off_lo) off_lo = r.c - t;
        if (r.c - t > off_hi) off_hi = r.c - t;
    endtask

    task boundary(input int pre, input int hold);
        acq_cfg c;
        rec_exp x;
        record  r;
        longint t;
        c = new_cfg(pre, 8);
        c.decim_factor = 16;
        c.trig_src = TS_LEVEL; c.slope = SL_EITHER; c.level = 0; c.hyst = 64; c.holdoff = hold;
        info($sformatf("boundary: pre %0d holdoff %0d, arm offset %0d..%0d", pre, hold, off_lo, off_hi));
        configure(c);
        e.make_exp(c, TE_LEVEL, x);
        e.ctrl_pulse(CTRL_ARM_MASK);
        t = e.mon.now();
        x.h_lo = t + off_lo - 3;
        x.h_hi = t + off_hi + 3;
        x.arm_margin = 0;
        x.tight = 1;
        get_record(x, r, 2000);
        check(r != null && r.unique_c, "boundary record not uniquely aligned (no exact trigger check)");
        wait_idle("boundary");
    endtask

    virtual task run();
        int     nlev, nrec;
        acq_cfg c;
        record  r;
        int     bnd_pre[8], bnd_hold[8];
        bnd_pre  = '{1, 4, 4, 4, 9, 2, 3, 0};
        bnd_hold = '{0, 1, 2, 5, 17, 33, 0, 3};
        e.sink.set_backpressure(80, 1, 10);

        // ---- 1. slopes x levels x hysteresis on the BFM sine (+-19660, code x 64)
        for (int sl = SL_RISE; sl <= SL_EITHER; sl++) begin
            sine_rec(sl, 0, 256);
            sine_rec(sl, 4000, 0);
            sine_rec(sl, -5000, 2000);
        end

        // ---- 2. first sample past the level (no false trigger), 3. hysteresis re-arm
        // rising, level 2000, hyst 1000: arm at 4000 (above). Dip to 1500 (below the
        // level, not below 1000): no re-arm, back to 4000: no trigger. Then 0 (below
        // 1000): re-armed, 4000: trigger.
        dc_seq(SL_RISE, 2000, 1000, 4000, '{1500, 4000, 0, 4000}, 3);
        // falling, level -2000, hyst 1000: arm at -4000, rise to -1500 (no re-arm), back,
        // then 0 (above -1000): re-armed, -4000: trigger
        dc_seq(SL_FALL, -2000, 1000, -4000, '{-1500, -4000, 0, -4000}, 3);
        // either: arm above; going below is a falling crossing only once armed by > LEVEL+HYST
        // (the input never was above it since the arm) -> first fire on the way back up
        dc_seq(SL_EITHER, 0, 2000, 1000, '{-1000, -3000, 3000}, 2);
        e.adc.set_sine(0.6, 193.0e3, 0.0);
        e.wait_adc(50);

        // ---- 4. holdoff (in decimated samples, after the PRE_LEN fill)
        sine_rec(SL_RISE, 0, 256, 300, 32, 64);
        sine_rec(SL_FALL, 1000, 128, 777, 0, 16);
        sine_rec(SL_EITHER, -2000, 64, 1, 8, 8);

        // ---- 5. random configs: decimation, ADC sine and triangle test source
        nlev = 0;
        nrec = 0;
        repeat (16) begin
            c = new_cfg();
            c.max_span = 1 << 14;
            if (!c.randomize() with { trig_src == TS_LEVEL; auto_en == 0;
                                      pattern inside {PAT_ADC, PAT_TRI};
                                      level inside {[-5000:5000]}; hyst <= 1500;
                                      decim_mode == DM_AVG -> avg_log2 <= 5;
                                      decim_mode != DM_AVG -> decim_factor <= 32;
                                      pattern == PAT_TRI -> (amp inside {[300:500]} && offs inside {[-50:50]} &&
                                                             phase_k inside {[20:200]});
                                      holdoff <= 200; })
                check(0, "randomize");
            info($sformatf("random: %s", c.sprint()));
            arm_force_fallback(c, TE_ANY, r, 600, 3000);
            if (r != null) begin
                nrec++;
                if (!r.forced()) nlev++;
            end
            wait_idle("after random record");
        end
        info($sformatf("random: %0d of %0d records level-triggered", nlev, nrec));
        check(nlev >= nrec - 2, $sformatf("too few level triggers (%0d of %0d)", nlev, nrec));

        // ---- 6. exact PRE_LEN / HOLDOFF boundaries
        e.axil.max_delay = 0;
        e.adc.set_square(0.5, 50.0e6 / 32.0, 0.0);
        e.wait_adc(50);
        c = new_cfg(24, 8);
        c.decim_factor = 16;
        repeat (4) calib_arm(c);
        info($sformatf("arm offset after the ARM write: %0d..%0d samples", off_lo, off_hi));
        check(off_hi - off_lo <= 6, $sformatf("arm offset spread %0d..%0d too wide for the boundary check", off_lo, off_hi));
        foreach (bnd_pre[i]) boundary(bnd_pre[i], bnd_hold[i]);
        e.axil.max_delay = 2;
        e.adc.set_sine(0.6, 193.0e3, 0.0);
    endtask
endclass
