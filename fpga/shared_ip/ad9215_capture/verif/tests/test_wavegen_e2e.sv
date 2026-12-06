// test_wavegen_e2e: waveform generator end to end. Registers (TEST_CTRL 8/9/10, TEST_P2P,
// TEST_DUTY, TEST_DC.OFFSET_CODES, TEST_PHASE_INC) -> ARM -> FORCE -> AXIS record.
// Every record gets the full bit-exact check (ref_model), plus measurements from the
// samples alone:
//   square:   two levels exactly offset + ceil(p2p/2) / offset - floor(p2p/2), rising
//             edges exactly one period apart (period 2^32 / inc), high samples per period
//             = floor or ceil of duty * period, no OR
//   triangle: max / min within one slope step of offset + ceil(p2p/2) / - floor(p2p/2),
//             |step| = 2 p2p / period +-1, rising crossings of the offset one period apart
//   sine:     independent real-math model (wg_real_check; square / triangle exact): every sample within +-1 code
//             of floor(offset + p2p/2 sin + 1/2) and within the table error bound; mean = offset +-1
//   decimation: one sine record with average x4 (ref model only)
class test_wavegen_e2e extends test_base;
    function new(env e);
        super.new(e);
        name = "test_wavegen_e2e";
        timeout_us = 30000;
    endfunction

    // indices i where the sample crosses `lvl` upward (s[i-1] < lvl <= s[i])
    function void rising(input record r, input int lvl, ref int idx[$]);
        idx.delete();
        for (int i = 1; i < r.smp.size(); i++)
            if (wcode(r.smp[i - 1]) < lvl && wcode(r.smp[i]) >= lvl) idx.push_back(i);
    endfunction

    task square(input int p2p, input int offs, input int k, input int duty);
        acq_cfg c;
        record  r;
        int     hi, lo, per, nh, exp_h, idx[$];
        c = wg_cfg(PAT_SQD, p2p, offs, k, duty);
        wg_record(c, r);
        if (r == null) return;
        hi  = offs + (p2p + 1) / 2;
        lo  = offs - p2p / 2;
        per = 4096 / k;
        foreach (r.smp[i])
            if (wcode(r.smp[i]) != hi && wcode(r.smp[i]) != lo) begin
                check(0, $sformatf("square sample %0d = %0d, levels %0d / %0d", i, wcode(r.smp[i]), hi, lo));
                break;
            end
        check(n_or(r) == 0, $sformatf("square: %0d OR words", n_or(r)));
        rising(r, hi, idx);
        check(idx.size() >= 3, $sformatf("square: %0d rising edges", idx.size()));
        // phase[31:16] steps 65536 / per per sample, high while < duty: floor or ceil of
        // duty * per / 65536 high samples per period (depends on the start phase)
        exp_h = (duty * per + 65535) / 65536;
        for (int j = 1; j < idx.size(); j++) begin
            check(idx[j] - idx[j - 1] == per, $sformatf("square period %0d, expected %0d", idx[j] - idx[j - 1], per));
            nh = 0;
            for (int i = idx[j - 1]; i < idx[j]; i++) nh += (wcode(r.smp[i]) == hi);
            check(nh == exp_h || nh == (duty * per) / 65536, $sformatf("square: %0d high samples per period, expected %0d (duty %0d)", nh, exp_h, duty));
        end
        void'(wg_real_check(r, c, 0, 1.0));
        info($sformatf("square: levels %0d / %0d, period %0d, %0d high per period", hi, lo, per, exp_h));
    endtask

    task triangle(input int p2p, input int offs, input int k);
        acq_cfg c;
        record  r;
        int     hi, lo, per, mn, mx, st, d, idx[$];
        c = wg_cfg(PAT_TRI2, p2p, offs, k, 32768, 256, 1792);
        wg_record(c, r);
        if (r == null) return;
        hi  = offs + (p2p + 1) / 2;
        lo  = offs - p2p / 2;
        per = 4096 / k;
        st  = (2 * p2p + per - 1) / per;   // max step per sample (ceil)
        mn = 1000;  mx = -1000;
        foreach (r.smp[i]) begin
            if (wcode(r.smp[i]) < mn) mn = wcode(r.smp[i]);
            if (wcode(r.smp[i]) > mx) mx = wcode(r.smp[i]);
            if (i > 0) begin
                d = wcode(r.smp[i]) - wcode(r.smp[i - 1]);
                if (d < 0) d = -d;
                if (d > st + 1) begin
                    check(0, $sformatf("triangle step %0d at %0d, max %0d", d, i, st + 1));
                    break;
                end
            end
        end
        check(mx <= hi && mx >= hi - st, $sformatf("triangle max %0d, expected %0d (-%0d)", mx, hi, st));
        check(mn >= lo && mn <= lo + st, $sformatf("triangle min %0d, expected %0d (+%0d)", mn, lo, st));
        check(n_or(r) == 0, $sformatf("triangle: %0d OR words", n_or(r)));
        rising(r, offs, idx);
        check(idx.size() >= 2, $sformatf("triangle: %0d rising crossings", idx.size()));
        for (int j = 1; j < idx.size(); j++)
            check(idx[j] - idx[j - 1] == per, $sformatf("triangle period %0d, expected %0d", idx[j] - idx[j - 1], per));
        void'(wg_real_check(r, c, 0, 1.0));
        info($sformatf("triangle: min %0d max %0d (ideal %0d / %0d), period %0d", mn, mx, lo, hi, per));
    endtask

    task sine(input int p2p, input int offs, input int k, input int pre = 256, input int post = 768);
        acq_cfg c;
        record  r;
        longint sum, cand;
        c = wg_cfg(PAT_SIN2, p2p, offs, k, 32768, pre, post);
        wg_record(c, r);
        if (r == null) return;
        cand = wg_real_check(r, c);
        // mean over whole periods only when the record holds an integer number of them
        if ((k * (pre + post)) % 4096 == 0) begin
            sum = 0;
            foreach (r.smp[i]) sum += wcode(r.smp[i]);
            check(sum >= longint'(offs - 1) * r.smp.size() && sum <= longint'(offs + 1) * r.smp.size(),
                  $sformatf("sine mean %0.2f, offset %0d", real'(sum) / r.smp.size(), offs));
        end
    endtask

    virtual task run();
        acq_cfg c;
        record  r;
        e.sink.set_backpressure(85, 1, 6);
        square(600, -50, 64, 19661);        // 30 % (20 / 64 samples high)
        square(301, 100, 16, 32768);        // 50 %, odd p2p: +151 / -150
        square(1023, -1, 128, 49152);       // full scale, 75 %
        triangle(801, 20, 4);               // period 1024
        triangle(1023, -1, 16);             // full scale
        sine(1000, 10, 13);                 // non-integer period (315.1 samples)
        sine(1023, -1, 64);                 // full scale, 16 whole periods
        sine(300, -200, 1, 0, 4096);        // one whole period, full depth
        // sine through the average decimator (ref model only)
        c = wg_cfg(PAT_SIN2, 700, 0, 5, 32768, 64, 192);
        c.decim_mode = DM_AVG;
        c.avg_log2 = 2;
        wg_record(c, r);
    endtask
endclass
