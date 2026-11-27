// test_trigger_auto: auto trigger (TRIG_CFG.AUTO): fires after AUTO_TIMEOUT decimated
// samples in WAIT_FOR_TRIGGER without a trigger (and not before HOLDOFF).
//   - level never reached: AUTO_TRIG record; the tight check replays the arm and
//     requires the trigger exactly at wait sample max(AUTO_TIMEOUT, HOLDOFF)
//   - SW source (no FORCE): auto fires; ext source without an edge: auto fires
//   - level reachable before the timeout: level trigger wins (no AUTO_TRIG flag)
//   - AUTO_TIMEOUT 0: fires on the first WAIT sample; holdoff > timeout: at holdoff
//   - auto off: no record (FORCE_TRIG while idle is ignored); FORCE_TRIG then gives
//     FORCED (not AUTO_TRIG)
//   - REC_INFO.AUTO_TRIG / FORCED, decimation modes
class test_trigger_auto extends test_base;
    function new(env e);
        super.new(e);
        name = "test_trigger_auto";
        timeout_us = 30000;
    endfunction

    task one(input acq_cfg c, input int trig);
        record r;
        info($sformatf("auto: %s expect %0d", c.sprint(), trig));
        arm_and_get_record(c, trig, r, -1, 3000);
        if (r != null) check(r.complete(), "record complete");
        wait_idle("after record");
    endtask

    virtual task run();
        acq_cfg c;
        rec_exp x;
        record  r;
        logic [31:0] v;
        e.sink.set_backpressure(75, 2, 10);
        e.adc.set_sine(0.6, 193.0e3, 0.0);

        // level out of reach (sine peaks at ~ +-19660)
        c = new_cfg(40, 40);
        c.trig_src = TS_LEVEL; c.level = 30000; c.auto_en = 1; c.auto_timeout = 100;
        one(c, TE_AUTO);
        c.auto_timeout = 0;                     // first WAIT sample
        one(c, TE_AUTO);
        c.pre_len = 0; c.auto_timeout = 1;
        one(c, TE_AUTO);
        c.pre_len = 20; c.auto_timeout = 50; c.holdoff = 300;   // holdoff > timeout
        one(c, TE_AUTO);
        c.holdoff = 0;
        c.trig_src = TS_SW;  c.auto_timeout = 333;              // SW source, no FORCE
        one(c, TE_AUTO);
        c.trig_src = TS_EXT; c.auto_timeout = 77;               // ext source, no edge
        one(c, TE_AUTO);
        // level reachable well before the timeout: level wins
        c.trig_src = TS_LEVEL; c.level = 0; c.hyst = 256; c.auto_timeout = 3000;
        one(c, TE_LEVEL);
        // decimation
        c.level = -30000; c.slope = SL_FALL; c.auto_timeout = 64;
        c.decim_mode = DM_SAMPLE; c.decim_factor = 9;   one(c, TE_AUTO);
        c.decim_mode = DM_AVG;    c.avg_log2 = 4;       one(c, TE_AUTO);
        c.decim_mode = DM_PEAK;   c.decim_factor = 6;   c.avg_log2 = 0;  one(c, TE_AUTO);

        // auto off: nothing until FORCE_TRIG (a FORCE_TRIG while idle is not remembered)
        c = new_cfg(16, 16);
        c.trig_src = TS_LEVEL; c.level = 30000; c.auto_en = 0; c.auto_timeout = 10;
        configure(c);
        force_trig();
        e.wait_aclk(50);
        arm(c, TE_FORCED, x);
        expect_no_packet(30, "auto off, level never reached");
        force_trig();
        get_record(x, r, 2000);
        if (r != null && r.complete()) check_rec_regs(r);
        e.rd(A_REC_INFO, v);
        check(v[REC_INFO_FORCED_LSB] && !v[REC_INFO_AUTO_TRIG_LSB], $sformatf("REC_INFO %h after forced record", v));
        wait_idle("after forced record");

        // random: auto with level / SW source
        repeat (8) begin
            c = new_cfg();
            c.max_span = 1 << 13;
            if (!c.randomize() with { auto_en == 1; auto_timeout <= 400; pattern == PAT_ADC;
                                      trig_src == TS_SW || (trig_src == TS_LEVEL && level inside {[-3000:3000]}); })
                check(0, "randomize");
            one(c, (c.trig_src == TS_SW) ? TE_AUTO : TE_ANY);
        end
    endtask
endclass
