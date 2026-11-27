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

    // ADC input helpers (codes -> volts at the BFM input)
    function real code_v(input real code); return code * LSB_V; endfunction
    // sample word value of a code: the 10-bit code sits in [15:6]
    function int  q15(input real code);    return int'(code * 64.0); endfunction
endclass
