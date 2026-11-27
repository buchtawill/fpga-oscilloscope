// test_abort: CTRL.ABORT in every phase (agents/rtl/ad9215_capture_arch.md, "abort"):
//   FILL, WAIT_FOR_TRIGGER, POST   no packet; idle; IRQ TRIG only if the trigger came (POST)
//   header                         header finishes, 0 samples, trailer ABORTED (min 0x7FFE,
//                                  max 0x8000, count 0)
//   samples                        no more samples after the abort, trailer ABORTED with the
//                                  real count; the samples sent are checked by the ref model
//   stalled sample beat            the presented beat is still sent (count = beats before + 1)
//   trailer                        trailer unchanged (COMPLETE)
//   every abort: no REC_DONE, REC_COUNT / REC_* / next seq unchanged; the next record is
//   normal. Also: ABORT while idle, ABORT of a continuous run (no re-arm afterwards).
class test_abort extends test_base;
    logic [31:0] q0[7];

    function new(env e);
        super.new(e);
        name = "test_abort";
        timeout_us = 30000;
    endfunction

    // after an abort: idle, no REC_DONE, REC_* unchanged; TRIG as expected
    task after_abort(input string what, input int exp_trig);
        logic [31:0] v;
        wait_idle(what);
        e.rd(A_IRQ_STATUS, v);
        check(!v[IRQ_STATUS_REC_DONE_LSB], $sformatf("%s: REC_DONE set after abort", what));
        if (exp_trig >= 0)
            check(v[IRQ_STATUS_TRIG_LSB] == exp_trig, $sformatf("%s: IRQ_STATUS.TRIG %b, expected %0d", what, v[IRQ_STATUS_TRIG_LSB], exp_trig));
        check_rec_regs_same(q0, what);
        clear_irqs();
    endtask

    task normal_record(input string what);
        acq_cfg c;
        record  r;
        c = new_cfg(48, 80);
        c.pattern = PAT_RAMP;
        arm_and_get_record(c, TE_FORCED, r, 60);
        check(r != null && r.complete(), {what, ": normal record after abort"});
        clear_irqs();
        rec_regs(q0);
        wait_idle("after normal record");
    endtask

    // abort before the readout (st: state to reach first)
    task abort_acq(input int st);
        acq_cfg c;
        rec_exp x;
        string  what;
        what = $sformatf("abort in state %0d", st);
        info(what);
        c = new_cfg(e.depth / 3, e.depth / 2);
        c.trig_src = TS_LEVEL; c.level = 30000;       // never
        configure(c);
        arm(c, TE_ANY, x);
        if (st == ACQ_POST) begin
            wait_state(ACQ_WAIT, what);
            force_trig();
        end
        wait_state(st, what, 400000);
        e.wait_adc($urandom_range(0, 200));
        abort();
        expect_no_packet(100, what);
        after_abort(what, (st == ACQ_POST));
    endtask

    // abort during the readout. mode: 0 header, 1 samples, 2 stalled sample beat, 3 trailer
    task abort_ro(input int mode);
        acq_cfg c;
        rec_exp x;
        record  r;
        int     n, k, c0;
        string  what;
        what = $sformatf("abort in readout mode %0d", mode);
        n = 600;
        c = new_cfg(200, n - 200);
        c.pattern = (mode == 1) ? PAT_ADC : PAT_SINE;
        c.amp = 400;
        configure(c);
        arm(c, TE_FORCED, x);
        x.abort_mode = (mode == 3) ? AB_NO : AB_YES;
        x.counts = 0;
        k = $urandom_range(1, n - 40);     // (the ABORT write takes a few cycles)
        info($sformatf("%s (k %0d)", what, k));
        case (mode)
            0: begin
                e.sink.hold = 1;
                e.wait_adc(250);
                force_trig();
                wait (e.axis_vif.tvalid === 1'b1);
                e.wait_aclk($urandom_range(0, 5));
                abort();
                e.wait_aclk(20);
                e.sink.hold = 0;
            end
            1: begin
                e.wait_adc(250);
                force_trig();
                wait_words(HDR_W + k);
                abort();
            end
            2: begin
                e.wait_adc(250);
                force_trig();
                wait_words(HDR_W + k);
                e.sink.hold = 1;
                e.wait_aclk(6);
                c0 = e.sink.cur.size();
                check(e.axis_vif.tvalid === 1'b1, "stalled: sample beat presented");
                abort();
                e.wait_aclk(20);
                check(e.sink.cur.size() == c0, "stalled: beats accepted while TREADY low");
                e.sink.hold = 0;
            end
            default: begin
                e.wait_adc(250);
                force_trig();
                wait_words(HDR_W + n + 1 + (k % 9));
                e.sink.hold = 1;
                e.wait_aclk(3);
                abort();
                e.wait_aclk(10);
                e.sink.hold = 0;
            end
        endcase
        get_record(x, r, 2000);
        if (r != null) begin
            case (mode)
                0: check(r.smp.size() == 0 && r.tmin == 32'h7FFE && r.tmax == -32768 && r.tsent == 0,
                         $sformatf("header abort: %s min %h max %h", r.sprint(), r.tmin, r.tmax));
                1: check(r.smp.size() < n, $sformatf("sample abort: %s", r.sprint()));
                2: check(r.smp.size() == c0 - HDR_W + 1,
                         $sformatf("stalled abort: %0d samples sent, %0d words before the abort", r.smp.size(), c0));
                default: check(r.complete() && r.smp.size() == n, $sformatf("trailer abort: %s", r.sprint()));
            endcase
            if (r.smp.size() > 0 && r.smp.size() < n) info($sformatf("aborted after %0d samples", r.smp.size()));
        end
        after_abort(what, 1);
    endtask

    virtual task run();
        acq_cfg c;
        rec_exp x;
        record  r;
        e.adc.set_sine(0.6, 193.0e3, 0.0);
        e.sink.set_backpressure(70, 2, 10);
        normal_record("start");
        abort();                        // idle: harmless
        after_abort("abort while idle", 0);
        repeat (2) begin
            abort_acq(ACQ_FILL);
            normal_record("fill");
            abort_acq(ACQ_WAIT);
            normal_record("wait");
            abort_acq(ACQ_POST);
            normal_record("post");
            for (int m = 0; m < 4; m++) begin
                abort_ro(m);
                normal_record($sformatf("readout %0d", m));
            end
        end
        repeat (4) begin
            abort_ro(1);
            normal_record("readout samples");
        end
        // continuous run aborted during the samples of its 3rd record: no re-arm
        info("abort a continuous run");
        c = new_cfg(100, 400);
        c.trig_src = TS_SW; c.auto_en = 1; c.auto_timeout = 30;
        configure(c);
        e.wr(A_CTRL, CTRL_CONTINUOUS_MASK);
        arm(c, TE_AUTO, x);
        repeat (2) begin
            get_record(x, r, 2000);
            e.make_exp(c, TE_AUTO, x);
        end
        x.abort_mode = AB_ANY;
        x.counts = 0;
        wait_words(HDR_W + 100);
        abort();
        get_record(x, r, 2000);
        wait_idle("after continuous abort");
        expect_no_packet(100, "continuous: re-arm after abort");
        e.wr(A_CTRL, 0);
        clear_irqs();
        rec_regs(q0);
        normal_record("after continuous");
    endtask
endclass
