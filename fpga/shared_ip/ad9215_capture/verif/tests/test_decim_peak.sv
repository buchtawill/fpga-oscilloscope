// test_decim_peak: DECIM_MODE = peak detect, a (min, max) word pair per DECIM_FACTOR window.
//   - factors 2 (minimum), 3, 8, 64, 255; odd and even record lengths / PRE_LEN (a
//     record may start or end in the middle of a pair, trigger on a min or a max word)
//   - ramp: min = first, max = last code of the window (max - min = factor - 1)
//   - ADC (BFM sine + noise), PRBS, test sine vs the ref model; min <= max per pair
//   - OR of the window on both words (saturating test sine)
//   - level trigger on the min/max stream (tight check), header DECIM_MODE = 2
class test_decim_peak extends test_base;
    function new(env e);
        super.new(e);
        name = "test_decim_peak";
        timeout_us = 30000;
    endfunction

    task one(input int pat, input int fac, input int pre, input int post, input int amp = 256,
             input int trig_src = TS_SW);
        acq_cfg c;
        record  r;
        int     p0;
        c = new_cfg(pre, post);
        c.pattern = pat;
        c.decim_mode = DM_PEAK;
        c.decim_factor = fac;
        c.amp = amp;
        c.phase_k = 53;
        c.trig_src = trig_src;
        info($sformatf("peak: pattern %0d factor %0d pre %0d post %0d amp %0d src %0d", pat, fac, pre, post, amp, trig_src));
        if (trig_src == TS_SW)
            arm_and_get_record(c, TE_FORCED, r, longint'(pre) * fac / 2 + $urandom_range(0, 40), 4000);
        else
            arm_force_fallback(c, TE_ANY, r, 1000, 4000);
        if (r == null) return;
        check(r.complete() && r.smp.size() == pre + post, $sformatf("record %s", r.sprint()));
        check(r.flags[7:6] == DM_PEAK, "header DECIM_MODE");
        // pairs: r.p (from the ref alignment) is 0 when sample 0 is a min word
        if (r.aligned) begin
            p0 = (r.p % 2 == 0) ? 0 : 1;
            for (int i = p0; i + 1 < r.smp.size(); i += 2) begin
                if (sval(r.smp[i]) > sval(r.smp[i + 1])) begin
                    check(0, $sformatf("pair at %0d: min %0d > max %0d", i, sval(r.smp[i]), sval(r.smp[i + 1])));
                    break;
                end
                if (r.smp[i][0] != r.smp[i + 1][0]) begin
                    check(0, $sformatf("pair at %0d: OR differs between min and max word", i));
                    break;
                end
                if (pat == PAT_RAMP && r.smp[i][15:6] != 10'(r.smp[i + 1][15:6] - (fac - 1)) &&
                    sval(r.smp[i + 1]) - sval(r.smp[i]) != (fac - 1) * 64) begin
                    // (a window across the ramp wrap has min -512, max 511)
                    if (!(sval(r.smp[i]) == -512 * 64 && sval(r.smp[i + 1]) == 511 * 64)) begin
                        check(0, $sformatf("ramp pair at %0d: %h %h, factor %0d", i, r.smp[i], r.smp[i + 1], fac));
                        break;
                    end
                end
            end
        end
        wait_idle("after record");
    endtask

    virtual task run();
        e.sink.set_backpressure(70, 3, 12);
        e.adc.set_sine(0.6, 193.0e3, 0.0);
        one(PAT_RAMP, 2, 32, 32);
        one(PAT_RAMP, 3, 31, 33);
        one(PAT_RAMP, 8, 0, 1);
        one(PAT_RAMP, 64, 5, 6);
        one(PAT_ADC, 2, 64, 64);
        one(PAT_ADC, 3, 63, 64);
        one(PAT_ADC, 8, 33, 31);
        one(PAT_ADC, 64, 16, 16);
        one(PAT_ADC, 255, 7, 8);
        one(PAT_ADC, 4, 64, 64, 256, TS_LEVEL);
        one(PAT_ADC, 9, 21, 64, 256, TS_LEVEL);
        one(PAT_PRBS, 4, 20, 20);
        one(PAT_SINE, 6, 40, 40, 300);
        one(PAT_SINE, 10, 40, 40, 650);         // clipping: OR on both words
        repeat (4) one(PAT_ADC, $urandom_range(2, 64), $urandom_range(0, 50), $urandom_range(1, 50));
    endtask
endclass
