// test_decim_avg: DECIM_MODE = average (mean of 2^AVG_COUNT_LOG2 samples).
//   - AVG_COUNT_LOG2 0..10 keep the scale: a constant code k averages to exactly
//     k * 64 (the code in [15:6]) for every n, incl. full scale (+511 / -512)
//   - ramp: the mean of 2^n consecutive codes (exact half-up rounding, low bits filled)
//   - ADC (BFM sine + noise) for every n vs the ref model (sum / 2^n, rounding)
//   - OR in any sample of the window sets the word's OR (saturating test square)
//   - header AVG_COUNT_LOG2 (byte 22) and DECIM_FACTOR (ignored in this mode)
class test_decim_avg extends test_base;
    function new(env e);
        super.new(e);
        name = "test_decim_avg";
        timeout_us = 40000;
    endfunction

    task one(input int pat, input int n, input int pre, input int post, input int cst = 0,
             input int amp = 256, input int fac = 0);
        acq_cfg c;
        record  r;
        c = new_cfg(pre, post);
        c.pattern = pat;
        c.decim_mode = DM_AVG;
        c.avg_log2 = n;
        c.decim_factor = fac;
        c.cst = cst;
        c.amp = amp;
        c.phase_k = 300;
        info($sformatf("avg: pattern %0d n %0d pre %0d post %0d cst %0d amp %0d", pat, n, pre, post, cst, amp));
        arm_and_get_record(c, TE_FORCED, r, (longint'(pre) << n) + $urandom_range(0, 50), 4000);
        if (r == null) return;
        check(r.complete() && r.smp.size() == pre + post, $sformatf("record %s", r.sprint()));
        check(r.w11 == n, $sformatf("header AVG_COUNT_LOG2 %0d, expected %0d", r.w11, n));
        if (pat == PAT_CONST)
            foreach (r.smp[i])
                if (r.smp[i] !== 16'(cst * 64)) begin
                    check(0, $sformatf("constant %0d averaged over 2^%0d: word %0d = %h, expected %h",
                                       cst, n, i, r.smp[i], 16'(cst * 64)));
                    break;
                end
        if (pat == PAT_SQUARE && amp > 511)
            foreach (r.smp[i])
                if (!r.smp[i][0]) begin
                    check(0, $sformatf("saturating square: word %0d without OR", i));
                    break;
                end
        wait_idle("after record");
    endtask

    virtual task run();
        e.sink.set_backpressure(80, 2, 10);
        e.adc.set_sine(0.6, 193.0e3, 0.0);
        for (int n = 0; n <= 10; n++) begin
            one(PAT_CONST, n, 4, 4, (n % 3 == 0) ? 511 : (n % 3 == 1) ? -512 : int'($urandom_range(0, 1022)) - 511);
            one(PAT_ADC, n, 8, (n <= 6) ? 24 : 8);
        end
        one(PAT_CONST, 3, 8, 8, 0, 256, 77);        // DECIM_FACTOR is ignored in average mode
        for (int n = 0; n <= 10; n += 2)
            one(PAT_RAMP, n, 4, 8);
        one(PAT_SQUARE, 3, 16, 16, 0, 700);
        one(PAT_SINE, 2, 16, 16, 0, 600);
        one(PAT_TRI, 5, 16, 16, 0, 300);
    endtask
endclass
