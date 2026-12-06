// test_wavegen_square: pattern 8 (square with duty) parameter edges. Every record: full
// bit-exact check (ref_model) + exact real-math check (wg_real_check, tol 0) + directed checks:
//   duty 0 (always low), 65536 and 0x1FFFF (always high), 1024 at period 64 (one high
//   sample per period), 65535; frequency inc 0 (DC), 2^31 (Nyquist: alternating), 2^32 -
//   2^20 (aliased); p2p 0 / 1 / 1023 (offset -1: rails, no OR) / 2047 (OR on every word);
//   offset +2047 / -2048 (all clamped, OR), offset 480 (only the high level clips);
//   last: inc 1 (slowest, off the grid: at most one edge in the record).
class test_wavegen_square extends test_base;
    function new(env e);
        super.new(e);
        name = "test_wavegen_square";
        timeout_us = 30000;
    endfunction

    // record; checks that all codes are in {hi, lo} with OR exactly on a clipped level;
    // returns the number of hi samples (0 if both levels clamp to the same code)
    task one(input int p2p, input int offs, input int k, input int duty, output record r,
             output int nh, input int pre = 64, input int post = 448);
        acq_cfg c;
        int     hi, lo, hc, lc;
        nh = 0;
        c = wg_cfg(PAT_SQD, p2p, offs, k, duty, pre, post);
        wg_record(c, r);
        if (r == null) return;
        void'(wg_real_check(r, c, 0, 1.0));
        hi = offs + (p2p + 1) / 2;
        lo = offs - p2p / 2;
        hc = (hi > 511) ? 511 : (hi < -512) ? -512 : hi;
        lc = (lo > 511) ? 511 : (lo < -512) ? -512 : lo;
        foreach (r.smp[i]) begin
            if (wcode(r.smp[i]) == hc && hc != lc) nh++;
            if (wcode(r.smp[i]) != hc && wcode(r.smp[i]) != lc) begin
                check(0, $sformatf("square sample %0d = %0d, levels %0d / %0d", i, wcode(r.smp[i]), hc, lc));
                break;
            end
            if (r.smp[i][0] != ((wcode(r.smp[i]) == hc) ? (hi != hc) : (lo != lc))) begin
                check(0, $sformatf("square sample %0d OR %b (levels %0d / %0d, unclamped %0d / %0d)",
                                   i, r.smp[i][0], hc, lc, hi, lo));
                break;
            end
        end
    endtask

    virtual task run();
        record r;
        int    nh, v, n;
        e.sink.set_backpressure(85, 1, 6);
        n = 512;
        // duty edges
        one(400, 0, 64, 0, r, nh);
        check(r != null && all_same(r, v) && v == -200, "duty 0: not constantly low");
        one(400, 0, 64, 65536, r, nh);
        check(r != null && all_same(r, v) && v == 200, "duty 65536: not constantly high");
        one(400, 0, 64, 17'h1FFFF, r, nh);
        check(r != null && all_same(r, v) && v == 200, "duty 0x1FFFF: not constantly high");
        one(400, 0, 64, 1024, r, nh);       // phase[31:16] steps 1024: one high per period
        check(nh == n / 64, $sformatf("duty 1024 / period 64: %0d high samples, expected %0d", nh, n / 64));
        one(400, 0, 64, 65535, r, nh);
        one(400, 0, 64, 1, r, nh);
        // frequency edges
        one(300, 0, 0, 32768, r, nh);       // inc 0: frozen phase
        check(r != null && all_same(r, v), "inc 0: square not constant");
        one(300, 0, 2048, 32768, r, nh);    // Nyquist
        if (r != null)
            for (int i = 1; i < r.smp.size(); i++)
                if (wcode(r.smp[i]) == wcode(r.smp[i - 1])) begin
                    check(0, $sformatf("inc 2^31: samples %0d / %0d equal (not alternating)", i - 1, i));
                    break;
                end
        one(300, 0, 4095, 16384, r, nh);    // inc 2^32 - 2^20: aliased to -f_adc / 4096
        one(300, 0, 1, 16384, r, nh, 0, 4096);  // slowest grid frequency, one whole period
        check(nh == 1024, $sformatf("period 4096, duty 1/4: %0d high samples", nh));
        // p2p edges
        one(0, 37, 64, 32768, r, nh);
        check(r != null && all_same(r, v) && v == 37 && n_or(r) == 0, "p2p 0: not DC at the offset");
        one(1, 0, 64, 32768, r, nh);         // levels 1 / 0
        one(1023, -1, 64, 32768, r, nh);     // rails, no OR
        check(r != null && n_or(r) == 0, "p2p 1023 / offset -1: OR set");
        one(2047, 0, 64, 32768, r, nh);      // 1024 / -1023: both clip
        check(r != null && n_or(r) == r.smp.size(), "p2p 2047: not every word OR");
        // offset saturation
        one(100, 2047, 64, 32768, r, nh);
        check(r != null && all_same(r, v) && v == 511 && n_or(r) == r.smp.size(), "offset 2047: not all 511 + OR");
        one(100, -2048, 64, 32768, r, nh);
        check(r != null && all_same(r, v) && v == -512 && n_or(r) == r.smp.size(), "offset -2048: not all -512 + OR");
        one(100, 480, 64, 32768, r, nh);     // high 530 clips, low 430 doesn't
        check(r != null && n_or(r) == nh && nh > 0, $sformatf("offset 480: %0d OR words, %0d high", n_or(r), nh));
        // slowest frequency (inc 1, off the phase grid: last)
        begin
            acq_cfg c;
            int     ne;
            c = wg_cfg(PAT_SQD, 400, 0, 1, 32768, 64, 448);
            wg_record_inc(c, 32'd1, r);
            ne = 0;
            if (r != null) for (int i = 1; i < r.smp.size(); i++) ne += (r.smp[i] != r.smp[i - 1]);
            check(r != null && ne <= 1, $sformatf("inc 1: %0d level changes in one record", ne));
        end
    endtask
endclass
