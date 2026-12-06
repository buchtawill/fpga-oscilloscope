// test_base.sv: base class of all tests (included into tb_pkg). A test extends it,
// sets `name` / `timeout_us` in new(), and overrides run(). tb_top calls env.init()
// (unless skip_init) and then run(); the watchdog fires after timeout_us.
class test_base;
    env          e;
    string       name = "test_base";
    int unsigned timeout_us = 20000;    // watchdog (simulated time)
    bit          skip_init = 0;         // test calls e.init() itself

    function new(env e);
        this.e = e;
    endfunction

    virtual task run();
    endtask

    function void check(input bit cond, input string msg);
        tb_check(cond, {name, ": ", msg});
    endfunction

    function void info(input string msg);
        $display("[%0t] %s: %s", $realtime, name, msg);
    endfunction

    function acq_cfg new_cfg(input int pre = 64, input int post = 64);
        acq_cfg c = new();
        c.depth = e.depth;
        c.set_default(pre, post);
        return c;
    endfunction

    task configure(input acq_cfg c);
        e.configure(c);
    endtask

    // ARM and build the expectation. tight: the acquisition starts right after the
    // write (ADC ready, not settling), so the arm time is known to the ref model.
    task arm(input acq_cfg c, input int trig, output rec_exp x, input bit tight = 1);
        e.make_exp(c, trig, x);
        x.h_lo = e.mon.now();
        e.ctrl_pulse(CTRL_ARM_MASK);
        x.h_hi  = e.mon.now() + 40;
        x.tight = tight;
    endtask

    task force_trig(); e.ctrl_pulse(CTRL_FORCE_TRIG_MASK); endtask
    task abort();      e.ctrl_pulse(CTRL_ABORT_MASK);      endtask

    task get_record(input rec_exp x, output record r, input int tmo_us = 5000);
        e.get_record(x, r, tmo_us);
    endtask

    // configure, ARM, optionally FORCE_TRIG after force_after adc_clk cycles, then
    // receive and check the record and the REC_* registers
    task arm_and_get_record(input acq_cfg c, input int trig, output record r,
                            input int force_after = -1, input int tmo_us = 5000);
        rec_exp x;
        configure(c);
        arm(c, trig, x);
        if (force_after >= 0) begin
            e.wait_adc(force_after);
            force_trig();
        end
        get_record(x, r, tmo_us);
        if (r != null && r.complete()) check_rec_regs(r);
    endtask

    // REC_* registers must equal the header / trailer of the last complete record
    task check_rec_regs(input record r);
        logic [31:0] v;
        e.rd(A_REC_LEN, v);     check(v == r.n, $sformatf("REC_LEN %0d, record %0d", v, r.n));
        e.rd(A_REC_TS_LO, v);   check(v == r.ts[31:0], $sformatf("REC_TS_LO %h, record %h", v, r.ts[31:0]));
        e.rd(A_REC_TS_HI, v);   check(v == r.ts[63:32], $sformatf("REC_TS_HI %h, record %h", v, r.ts[63:32]));
        e.rd(A_REC_INFO, v);
        check(v == (fld(r.flags[5:0], REC_INFO_AFE_LSB, REC_INFO_AFE_MASK) |
                    fld(r.auto_trig(), REC_INFO_AUTO_TRIG_LSB, REC_INFO_AUTO_TRIG_MASK) |
                    fld(r.forced(), REC_INFO_FORCED_LSB, REC_INFO_FORCED_MASK) |
                    fld(r.flags[7:6], REC_INFO_DECIM_MODE_LSB, REC_INFO_DECIM_MODE_MASK)),
              $sformatf("REC_INFO %h, record flags %h", v, r.flags));
        e.rd(A_REC_MINMAX, v);
        check(v == (fld(r.tmin, REC_MINMAX_MIN_LSB, REC_MINMAX_MIN_MASK) |
                    fld(r.tmax, REC_MINMAX_MAX_LSB, REC_MINMAX_MAX_MASK)),
              $sformatf("REC_MINMAX %h, trailer %0d/%0d", v, r.tmin, r.tmax));
        e.rd(A_REC_OVR_COUNT, v); check(v == r.tor, $sformatf("REC_OVR_COUNT %0d, trailer %0d", v, r.tor));
        e.rd(A_REC_COUNT, v);   check(v == e.n_complete, $sformatf("REC_COUNT %0d, expected %0d", v, e.n_complete));
    endtask

    // ERR_STATUS must be exactly `bits`; then clear them (W1C) and check IRQ_STATUS.ERR
    task expect_err(input logic [31:0] bits, input string what = "");
        logic [31:0] v;
        e.rd(A_ERR_STATUS, v);
        check(v == bits, $sformatf("%s: ERR_STATUS %h, expected %h", what, v, bits));
        e.rd(A_IRQ_STATUS, v);
        check(v[IRQ_STATUS_ERR_LSB] == (bits != 0), $sformatf("%s: IRQ_STATUS.ERR %b", what, v[IRQ_STATUS_ERR_LSB]));
        if (bits != 0) begin
            e.wr(A_ERR_STATUS, bits);
            e.rd(A_ERR_STATUS, v);
            check(v == 0, $sformatf("%s: ERR_STATUS %h after W1C", what, v));
            e.rd(A_IRQ_STATUS, v);
            check(v[IRQ_STATUS_ERR_LSB] == 0, $sformatf("%s: IRQ_STATUS.ERR still set after clear", what));
        end
    endtask

    // no packet (and no packet in progress) for `us` microseconds
    task expect_no_packet(input int us, input string what = "");
        #(real'(us) * 1000.0);
        check(e.sink.mb.num() == 0 && e.sink.cur.size() == 0,
              $sformatf("%s: unexpected packet (%0d queued, %0d words in progress)", what,
                        e.sink.mb.num(), e.sink.cur.size()));
    endtask

    task read_status(output logic [31:0] s);
        e.rd(A_STATUS, s);
    endtask

    function int acq_state(input logic [31:0] s);
        return int'(fget(s, STATUS_ACQ_STATE_LSB, STATUS_ACQ_STATE_MASK));
    endfunction

    // wait until no acquisition / readout / pending ARM
    task wait_idle(input string what = "", input longint max_cycles = 200000);
        longint w;
        e.poll(A_STATUS, STATUS_BUSY_MASK | STATUS_ARM_PENDING_MASK | STATUS_ACQ_STATE_MASK, 0, max_cycles, w);
        check(w >= 0, $sformatf("%s: core not idle", what));
    endtask

    task wait_state(input int st, input string what = "", input longint max_cycles = 200000);
        longint w;
        e.poll(A_STATUS, STATUS_ACQ_STATE_MASK, fld(st, STATUS_ACQ_STATE_LSB, STATUS_ACQ_STATE_MASK), max_cycles, w);
        check(w >= 0, $sformatf("%s: ACQ_STATE %0d not reached", what, st));
    endtask


    // ---------------------------------------------------------- misc helpers
    task clear_irqs();
        e.wr(A_IRQ_STATUS, IRQ_STATUS_REC_DONE_MASK | IRQ_STATUS_TRIG_MASK | IRQ_STATUS_OVR_MASK);
    endtask

    task read_irq(output logic [31:0] v);
        e.rd(A_IRQ_STATUS, v);
    endtask

    // REC_LEN .. REC_COUNT (7 registers), to check that an abort leaves them alone
    task rec_regs(output logic [31:0] q[7]);
        logic [7:0] a[7];
        a = '{A_REC_LEN, A_REC_TS_LO, A_REC_TS_HI, A_REC_INFO, A_REC_MINMAX, A_REC_OVR_COUNT, A_REC_COUNT};
        foreach (a[i]) e.rd(a[i], q[i]);
    endtask
    task check_rec_regs_same(input logic [31:0] q0[7], input string what);
        logic [31:0] q[7];
        rec_regs(q);
        foreach (q[i]) check(q[i] == q0[i], $sformatf("%s: REC_* register %0d changed %h -> %h", what, i, q0[i], q[i]));
    endtask

    // wait until the packet in progress has >= n words (or a whole packet is queued)
    task wait_words(input int n, input int tmo_us = 5000);
        fork : f_ww
            wait (e.sink.cur.size() >= n || e.sink.mb.num() > 0);
            begin
                #(real'(tmo_us) * 1000.0);
                check(0, $sformatf("timeout waiting for %0d packet words", n));
            end
        join_any
        disable f_ww;
    endtask

    // wait for the record, no check (raw); null on timeout
    task get_raw(output record r, input int tmo_us = 5000);
        r = null;
        fork : f_gr
            e.sink.mb.get(r);
            #(real'(tmo_us) * 1000.0);
        join_any
        disable f_gr;
    endtask

    // arm and expect the trigger kind; force when no record came within force_us
    // (level trigger that may never fire). Returns the checked record.
    task arm_force_fallback(input acq_cfg c, input int trig, output record r, input int force_us,
                            input int tmo_us = 5000, input bit tight = 1);
        rec_exp x;
        configure(c);
        arm(c, trig, x, tight);
        get_raw(r, force_us);
        if (r == null) begin
            force_trig();
            get_raw(r, tmo_us);
        end
        if (r == null) begin
            check(0, $sformatf("no record (%s)", c.sprint()));
            return;
        end
        e.check_record(r, x);
        if (r.complete()) check_rec_regs(r);
    endtask

    // ---------------------------------------------------------- waveform generator helpers
    // code of a sample word (10-bit code in [15:6])
    function int wcode(input bit [15:0] w); return sval(w) / 64; endfunction

    // generator config (patterns 8-10), no decimation, SW trigger
    function acq_cfg wg_cfg(input int pat, input int p2p, input int offs, input int k,
                            input int duty = 32768, input int pre = 256, input int post = 768);
        acq_cfg c = new_cfg(pre, post);
        c.pattern = pat;   c.p2p = p2p;   c.offs = offs;   c.phase_k = k;   c.duty = duty;
        return c;
    endfunction

    // configure, ARM, force after the pre-trigger fill, full bit-exact record check
    task wg_record(input acq_cfg c, output record r, input int tmo_us = 5000);
        info($sformatf("pattern %0d p2p %0d offs %0d k %0d duty %0d (%0d samples)",
                       c.pattern, c.p2p, c.offs, c.phase_k, c.duty, c.pre_len + c.post_len));
        clear_irqs();
        arm_and_get_record(c, TE_FORCED, r, c.pre_len + 100, tmo_us);
        if (r != null) check(r.complete() && r.smp.size() == c.pre_len + c.post_len,
                             $sformatf("record %s", r.sprint()));
    endtask

    // ideal generator output from real math (independent of the RTL fixed point):
    // floor(offs + p2p/2 * w + 1/2), w = sin / square / triangle of the phase
    function real wg_ideal(input int kind, input longint ph, input int p2p, input int offs, input int duty,
                           input bit unrounded = 0);
        real f, w;
        f = real'(ph & 64'hFFFF_FFFF) / 4294967296.0;     // phase in periods [0, 1)
        case (kind)
            PAT_SQD:  w = (f * 65536.0 < real'(duty)) ? 1.0 : -1.0;
            PAT_TRI2: w = (f < 0.5) ? (4.0 * f - 1.0) : (3.0 - 4.0 * f);
            default:  w = $sin(2.0 * 3.14159265358979323846 * f);
        endcase
        if (unrounded) return real'(offs) + real'(p2p) / 2.0 * w;
        return $floor(real'(offs) + real'(p2p) / 2.0 * w + 0.5);
    endfunction

    // Independent check of patterns 8-10 (no decimation): some grid phase ph0 = c << GRID_LOG2
    // must reproduce every sample within +-tol codes of the ideal (saturated) value, and
    // >= min_exact of them exactly; OR only on rail words, and on every word whose ideal is
    // more than one code past a rail. Square / triangle on the phase grid are exact
    // (tol 0). Sine (table, 12 phase bits): tol 1 and, on unclamped samples, the analytic
    // bound |code - (offs + p2p/2 sin)| <= 1/2 + p2p/2 (pi/4096 + 1/65536) (rounding +
    // half-bin phase error + table rounding). The test phase grid sits on bin edges, so
    // the half-bin error is always there: ~75-100 % of the samples are exact, hence 0.6.
    // Returns the best candidate (-1: none).
    function longint wg_real_check(input record r, input acq_cfg c, input int tol = 1,
                                   input real min_exact = 0.6);
        int     n, ex, code, worst, d, best_ex, best_worst;
        longint best;
        real    id, idc, iu, bound, du;
        bit     ok;
        n = r.smp.size();
        best = -1;  best_ex = -1;  best_worst = 0;
        bound = 0.5 + real'(c.p2p) / 2.0 * (3.14159265358979323846 / 4096.0 + 1.0 / 65536.0) + 1e-9;
        // neighbouring grid phases may also fit within +-tol: keep the most exact one
        for (longint cand = 0; cand < (64'sd1 << (32 - GRID_LOG2)); cand++) begin
            ok = 1;  ex = 0;  worst = 0;
            for (int i = 0; i < n && ok; i++) begin
                id   = wg_ideal(c.kind(), (cand << GRID_LOG2) + longint'(i) * c.inc(), c.p2p, c.offs, c.duty);
                idc  = (id > 511.0) ? 511.0 : (id < -512.0) ? -512.0 : id;
                code = wcode(r.smp[i]);
                d    = code - int'(idc);
                if (d < 0) d = -d;
                if (d > tol) ok = 0;
                else begin
                    if (d == 0) ex++;
                    if (d > worst) worst = d;
                    if (r.smp[i][0] && code != 511 && code != -512) ok = 0;
                    if ((id > 512.0 || id < -513.0) && !r.smp[i][0]) ok = 0;
                    if (c.kind() == PAT_SIN2 && !r.smp[i][0]) begin
                        iu = wg_ideal(c.kind(), (cand << GRID_LOG2) + longint'(i) * c.inc(), c.p2p, c.offs, c.duty, 1);
                        du = real'(code) - iu;
                        if (du < 0.0) du = -du;
                        if (du > bound) ok = 0;
                    end
                end
            end
            if (ok && ex > best_ex) begin best = cand; best_ex = ex; best_worst = worst; end
        end
        if (best < 0) begin
            check(0, $sformatf("pattern %0d vs real model: no phase reproduces the record within +-%0d code(s) (%s)", c.pattern, tol, c.sprint()));
            return -1;
        end
        check(real'(best_ex) >= min_exact * real'(n),
              $sformatf("pattern %0d vs real model: only %0d / %0d samples exact (phase cand %0d)", c.pattern, best_ex, n, best));
        info($sformatf("pattern %0d vs real model: %0d / %0d exact, max error %0d code(s), phase cand %0d", c.pattern, best_ex, n, best_worst, best));
        return best;
    endfunction

    // record with an arbitrary TEST_PHASE_INC (off the GRID_LOG2 grid: the ref model's
    // phase search can't follow, so only header / trailer are checked). Leaves the
    // accumulator off the grid: use at the end of a test only.
    task wg_record_inc(input acq_cfg c, input logic [31:0] inc, output record r);
        rec_exp x;
        info($sformatf("pattern %0d p2p %0d offs %0d inc %h (off-grid, no sample model)", c.pattern, c.p2p, c.offs, inc));
        configure(c);
        e.wr(A_TEST_PHASE_INC, inc);
        e.wait_aclk(200);
        arm(c, TE_FORCED, x);
        x.check_samples = 0;
        e.wait_adc(c.pre_len + 100);
        force_trig();
        get_record(x, r);
    endtask

    // number of OR words; all samples equal (returns 1) and the value
    function int n_or(input record r);
        int k = 0;
        foreach (r.smp[i]) k += r.smp[i][0];
        return k;
    endfunction
    function bit all_same(input record r, output int code);
        code = (r.smp.size() > 0) ? wcode(r.smp[0]) : 0;
        foreach (r.smp[i]) if (wcode(r.smp[i]) != code) return 0;
        return 1;
    endfunction

    // ADC input helpers (codes -> volts at the BFM input)
    function real code_v(input real code); return code * LSB_V; endfunction
    // sample word value of a code: the 10-bit code sits in [15:6]
    function int  q15(input real code);    return int'(code * 64.0); endfunction
endclass
