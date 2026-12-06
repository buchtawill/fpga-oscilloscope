// test_wavegen_sine: pattern 10 (table sine) parameter edges. Every record: full bit-exact
// check (ref_model table model) + independent real-math check (wg_real_check: every sample
// within +-1 code of floor(offset + p2p/2 sin + 1/2) and the table error bound, OR rules) + directed:
//   p2p 0 (DC), 1, 2, 1023 with offset -1 (rails, no OR), 2047 (clips, OR on rail words);
//   offset +2047 / -2048 (all clamped, OR), offset 400 (only the top clips);
//   frequency inc 0 (DC), 2^31 (Nyquist: mirrored pairs), 1000 << 20 (~12 MHz at 50 MSPS),
//   slowest grid (one period of 4096), 2^32 - 2^20 (aliased / time-reversed);
//   last: inc 1 and 2^32 - 1 (off the grid: near-DC, steps <= 1 code).
class test_wavegen_sine extends test_base;
    function new(env e);
        super.new(e);
        name = "test_wavegen_sine";
        timeout_us = 40000;
    endfunction

    task one(input int p2p, input int offs, input int k, output record r,
             input int pre = 64, input int post = 448);
        acq_cfg c;
        c = wg_cfg(PAT_SIN2, p2p, offs, k, 32768, pre, post);
        wg_record(c, r);
        if (r != null) void'(wg_real_check(r, c));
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
        one(0, 12, 64, r);
        check(r != null && all_same(r, v) && v == 12 && n_or(r) == 0, "p2p 0: not DC at the offset");
        one(1, 0, 64, r);
        one(2, 0, 64, r);
        one(1023, -1, 64, r);
        if (r != null) begin
            minmax(r, mn, mx);
            check(mn <= -510 && mx >= 509 && n_or(r) == 0, $sformatf("p2p 1023 / offset -1: %0d..%0d, %0d OR", mn, mx, n_or(r)));
        end
        one(2047, 0, 32, r);
        check(r != null && n_or(r) > 0, "p2p 2047: no OR");
        // offset saturation
        one(500, 2047, 64, r);
        check(r != null && all_same(r, v) && v == 511 && n_or(r) == r.smp.size(), "offset 2047: not all 511 + OR");
        one(500, -2048, 64, r);
        check(r != null && all_same(r, v) && v == -512 && n_or(r) == r.smp.size(), "offset -2048: not all -512 + OR");
        one(600, 400, 64, r);               // top clips at 511, bottom 100 doesn't
        if (r != null) begin
            minmax(r, mn, mx);
            check(mx == 511 && mn >= 100 && mn <= 102 && n_or(r) > 0, $sformatf("offset 400: %0d..%0d, %0d OR", mn, mx, n_or(r)));
            foreach (r.smp[i]) if (r.smp[i][0] && wcode(r.smp[i]) != 511)
                check(0, $sformatf("offset 400: OR on code %0d", wcode(r.smp[i])));
        end
        // frequency edges
        one(800, 0, 0, r);
        check(r != null && all_same(r, v), "inc 0: sine not constant");
        one(800, -7, 2048, r);
        if (r != null)
            for (int i = 1; i < r.smp.size(); i++) begin
                d = (wcode(r.smp[i]) + 7) + (wcode(r.smp[i - 1]) + 7);
                if (d > 1 || d < -1) begin
                    check(0, $sformatf("inc 2^31: samples %0d / %0d = %0d / %0d not mirrored", i - 1, i,
                                       wcode(r.smp[i - 1]), wcode(r.smp[i])));
                    break;
                end
            end
        one(900, 0, 1000, r);
        one(1000, 0, 1, r, 0, 4096);        // one whole period
        if (r != null) begin
            minmax(r, mn, mx);
            check(mx == 500 && mn == -500, $sformatf("period 4096: %0d..%0d, expected -500..500", mn, mx));
        end
        one(700, 0, 4095, r);
        // near-DC (inc 1 / -1, off the phase grid: last)
        for (int j = 0; j < 2; j++) begin
            acq_cfg c;
            c = wg_cfg(PAT_SIN2, 1000, 0, 1, 32768, 64, 448);
            wg_record_inc(c, j ? 32'hFFFF_FFFF : 32'd1, r);
            if (r != null)
                for (int i = 1; i < r.smp.size(); i++) begin
                    d = wcode(r.smp[i]) - wcode(r.smp[i - 1]);
                    if (d > 1 || d < -1) begin
                        check(0, $sformatf("inc %0d: step %0d at %0d", j ? -1 : 1, d, i));
                        break;
                    end
                end
        end
    endtask
endclass
