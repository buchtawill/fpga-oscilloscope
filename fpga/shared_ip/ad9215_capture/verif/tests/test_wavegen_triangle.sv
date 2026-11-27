// test_wavegen_triangle: pattern 9 (triangle, p2p) parameter edges. Every record: full
// bit-exact check (ref_model) + exact real-math check (wg_real_check, tol 0) + directed checks:
//   p2p 0 (DC), 1 (codes offset / offset + 1), 1023 with offset -1 (rails, no OR), 2047
//   (clips both sides, OR on rail words only); offset +2047 / -2048 (all clamped, OR);
//   frequency inc 0 (DC), 2^31 (Nyquist: s[i] - off = -(s[i-1] - off) +-1), slowest grid
//   (one whole period of 4096, extremes within one step), 2^32 - 2^20 (aliased);
//   last: inc 1 (off the grid: monotonic, steps <= 1 code).
class test_wavegen_triangle extends test_base;
    function new(env e);
        super.new(e);
        name = "test_wavegen_triangle";
        timeout_us = 30000;
    endfunction

    task one(input int p2p, input int offs, input int k, output record r,
             input int pre = 64, input int post = 448);
        acq_cfg c;
        c = wg_cfg(PAT_TRI2, p2p, offs, k, 32768, pre, post);
        wg_record(c, r);
        if (r != null) void'(wg_real_check(r, c, 0, 1.0));
    endtask

    function void minmax(input record r, output int mn, output int mx);
        mn = 1000;  mx = -1000;
        foreach (r.smp[i]) begin
            if (wcode(r.smp[i]) < mn) mn = wcode(r.smp[i]);
            if (wcode(r.smp[i]) > mx) mx = wcode(r.smp[i]);
        end
    endfunction

    virtual task run();
        record r;
        int    v, mn, mx, d;
        e.sink.set_backpressure(85, 1, 6);
        // p2p edges
        one(0, -5, 64, r);
        check(r != null && all_same(r, v) && v == -5 && n_or(r) == 0, "p2p 0: not DC at the offset");
        one(1, 0, 64, r);
        if (r != null) begin
            minmax(r, mn, mx);
            check(mn == 0 && mx <= 1, $sformatf("p2p 1: codes %0d..%0d, expected 0..1", mn, mx));  // +1 only at phase 1/2 exactly
        end
        one(1023, -1, 16, r);               // rails (within one 8-code step: the grid may miss the peak)
        if (r != null) begin
            minmax(r, mn, mx);
            check(mn <= -504 && mx >= 503 && n_or(r) == 0, $sformatf("p2p 1023 / offset -1: %0d..%0d, %0d OR", mn, mx, n_or(r)));
        end
        one(2047, 0, 8, r);
        if (r != null) begin
            foreach (r.smp[i]) if (r.smp[i][0] && wcode(r.smp[i]) != 511 && wcode(r.smp[i]) != -512)
                check(0, $sformatf("p2p 2047: OR on code %0d", wcode(r.smp[i])));
            // |w| > 1023/2047 of the time clips: ~half the samples
            check(n_or(r) > r.smp.size() / 3 && n_or(r) < 2 * r.smp.size() / 3,
                  $sformatf("p2p 2047: %0d of %0d words OR", n_or(r), r.smp.size()));
        end
        // offset saturation
        one(300, 2047, 64, r);
        check(r != null && all_same(r, v) && v == 511 && n_or(r) == r.smp.size(), "offset 2047: not all 511 + OR");
        one(300, -2048, 64, r);
        check(r != null && all_same(r, v) && v == -512 && n_or(r) == r.smp.size(), "offset -2048: not all -512 + OR");
        // frequency edges
        one(500, 3, 0, r);
        check(r != null && all_same(r, v), "inc 0: triangle not constant");
        one(500, 3, 2048, r);
        if (r != null)
            for (int i = 1; i < r.smp.size(); i++) begin
                d = (wcode(r.smp[i]) - 3) + (wcode(r.smp[i - 1]) - 3);
                if (d > 1 || d < -1) begin
                    check(0, $sformatf("inc 2^31: samples %0d / %0d = %0d / %0d not mirrored", i - 1, i,
                                       wcode(r.smp[i - 1]), wcode(r.smp[i])));
                    break;
                end
            end
        one(600, 0, 1, r, 0, 4096);         // one whole period
        if (r != null) begin
            minmax(r, mn, mx);
            check(mx >= 299 && mx <= 300 && mn >= -300 && mn <= -299, $sformatf("period 4096: %0d..%0d", mn, mx));
        end
        one(600, 0, 4095, r);
        // slowest frequency (inc 1, off the phase grid: last)
        begin
            acq_cfg c;
            int     up, dn;
            c = wg_cfg(PAT_TRI2, 600, 0, 1, 32768, 64, 448);
            wg_record_inc(c, 32'd1, r);
            up = 0;  dn = 0;
            if (r != null)
                for (int i = 1; i < r.smp.size(); i++) begin
                    d = wcode(r.smp[i]) - wcode(r.smp[i - 1]);
                    if (d > 0) up++;
                    if (d < 0) dn++;
                    if (d > 1 || d < -1) check(0, $sformatf("inc 1: step %0d at %0d", d, i));
                end
            check(r != null && (up == 0 || dn == 0), $sformatf("inc 1: %0d up and %0d down steps", up, dn));
        end
    endtask
endclass
