// test_decim_sample: DECIM_MODE = sample (last sample of every DECIM_FACTOR window).
//   - DECIM_FACTOR 0 and 1 = no decimation, 2, 3, 5, 16, 100, 1000, 4000
//   - ramp source: consecutive words differ by exactly DECIM_FACTOR codes (mod 1024)
//   - ADC (BFM sine + noise), PRBS: every word vs the ref model
//   - OR is the OR over the whole window (saturating test sine, wide window): words
//     whose last sample is in range still carry OR when an earlier one clipped
//   - header DECIM_FACTOR / DECIM_MODE, full-depth record without decimation
class test_decim_sample extends test_base;
    function new(env e);
        super.new(e);
        name = "test_decim_sample";
        timeout_us = 40000 * imax(1, e.depth / 4096);
    endfunction

    task one(input int pat, input int fac, input int pre, input int post, input int amp = 256,
             input int trig_src = TS_SW);
        acq_cfg c;
        record  r;
        int     W, n_or;
        c = new_cfg(pre, post);
        c.pattern = pat;
        c.decim_factor = fac;
        c.amp = amp;
        c.phase_k = 37;
        c.trig_src = trig_src;
        W = (fac < 2) ? 1 : fac;
        info($sformatf("sample decim: pattern %0d factor %0d pre %0d post %0d", pat, fac, pre, post));
        if (trig_src == TS_SW)
            arm_and_get_record(c, TE_FORCED, r, longint'(pre) * W + $urandom_range(0, 50), 4000);
        else
            arm_force_fallback(c, TE_ANY, r, 1000, 4000);
        if (r == null) return;
        check(r.complete() && r.smp.size() == pre + post, $sformatf("record %s", r.sprint()));
        check(r.dfac == fac, $sformatf("header DECIM_FACTOR %0d", r.dfac));
        if (pat == PAT_RAMP)
            for (int i = 1; i < r.smp.size(); i++)
                if (r.smp[i][15:6] != 10'(r.smp[i - 1][15:6] + W)) begin
                    check(0, $sformatf("ramp step at %0d: %h -> %h, factor %0d", i, r.smp[i - 1], r.smp[i], W));
                    break;
                end
        n_or = 0;
        foreach (r.smp[i]) n_or += r.smp[i][0];
        if (pat == PAT_SINE && amp > 511) check(n_or > 0, "saturating sine: no OR in the record");
        wait_idle("after record");
    endtask

    virtual task run();
        int D;
        D = e.depth;
        e.sink.set_backpressure(70, 3, 12);
        e.adc.set_sine(0.6, 193.0e3, 0.0);
        one(PAT_RAMP, 0, 32, 32);
        one(PAT_RAMP, 1, 32, 32);
        one(PAT_RAMP, 2, 20, 40);
        one(PAT_RAMP, 3, 50, 10);
        one(PAT_RAMP, 1000, 4, 4);
        one(PAT_ADC, 0, 64, 64);
        one(PAT_ADC, 5, 64, 64);
        one(PAT_ADC, 16, 32, 64, 256, TS_LEVEL);
        one(PAT_ADC, 100, 16, 16);
        one(PAT_ADC, 4000, 2, 3);
        one(PAT_PRBS, 7, 40, 40);
        one(PAT_SINE, 16, 64, 64, 600);         // clipping inside the window -> OR
        one(PAT_SINE, 1, 64, 64, 700);
        one(PAT_ADC, 0, D / 2, D / 2);          // full ring
        one(PAT_RAMP, 2, 1, D - 1);
        repeat (4) begin
            int f;
            f = $urandom_range(2, 300);
            one(($urandom_range(1)) ? PAT_ADC : PAT_RAMP, f, $urandom_range(0, 40), $urandom_range(1, 40));
        end
    endtask
endclass
