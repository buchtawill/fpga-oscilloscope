// test_continuous: CTRL.CONTINUOUS re-arms automatically after each record's TLAST.
//   - one ARM, then N records back to back: seq increments by 1 (no lost or duplicated
//     record), REC_COUNT matches, timestamps increase, every record checked by the ref
//     model; the re-arm happens right after TLAST (tight trigger check with the arm
//     window at the previous TLAST)
//   - auto trigger, level trigger on the BFM sine, decimation, random backpressure,
//     record sizes up to half the ring
//   - stop: clearing CONTINUOUS lets the acquisition in progress finish (at most one
//     more record), then the core goes idle and sends nothing more
//   - ARM while continuous is running: ERR_STATUS.ARM_BUSY, stream unaffected
class test_continuous extends test_base;
    function new(env e);
        super.new(e);
        name = "test_continuous";
        timeout_us = 40000 * imax(1, e.depth / 4096);
    endfunction

    task run_cont(input acq_cfg c, input int trig, input int nrec, input bit arm_busy_check = 0);
        rec_exp      x;
        record       r;
        longint      prev_tlast;
        logic [31:0] v;
        int          seq0;
        info($sformatf("continuous: %0d records, %s", nrec, c.sprint()));
        configure(c);
        e.wr(A_CTRL, CTRL_CONTINUOUS_MASK);
        seq0 = e.n_complete;
        arm(c, trig, x);
        for (int i = 0; i < nrec; i++) begin
            if (i > 0) begin
                e.make_exp(c, trig, x);
                x.h_lo  = prev_tlast;
                x.h_hi  = prev_tlast + 60;
                x.tight = 1;
            end
            if (arm_busy_check && i == nrec / 2) begin
                e.ctrl_pulse(CTRL_ARM_MASK);
                e.rd(A_ERR_STATUS, v);
                check(v == ERR_STATUS_ARM_BUSY_MASK, $sformatf("ARM during continuous: ERR_STATUS %h", v));
                e.wr(A_ERR_STATUS, v);
            end
            get_record(x, r, 4000);
            if (r == null) return;
            check(r.complete() && r.seq == ((seq0 + i) & 16'hFFFF),
                  $sformatf("continuous record %0d: %s", i, r.sprint()));
            prev_tlast = r.tlast_h;
        end
        // stop: at most one more record (the acquisition already re-armed)
        e.wr(A_CTRL, 0);
        e.make_exp(c, trig, x);
        x.h_lo = prev_tlast;
        x.h_hi = prev_tlast + 60;
        x.tight = 1;
        get_raw(r, 1500);
        if (r != null) begin
            info("one more record after clearing CONTINUOUS");
            e.check_record(r, x);
        end
        wait_idle("after stopping continuous");
        expect_no_packet(100, "after stop");
        e.rd(A_REC_COUNT, v);
        check(v == e.n_complete, $sformatf("REC_COUNT %0d, %0d records received", v, e.n_complete));
        e.rd(A_IRQ_STATUS, v);
        check(v[IRQ_STATUS_REC_DONE_LSB], "IRQ_STATUS.REC_DONE");
        clear_irqs();
    endtask

    virtual task run();
        acq_cfg c;
        int     D;
        D = e.depth;
        e.adc.set_sine(0.6, 193.0e3, 0.0);
        // auto trigger (level out of reach), no backpressure, small records
        e.sink.set_backpressure(100);
        c = new_cfg(16, 16);
        c.trig_src = TS_LEVEL; c.level = 30000; c.auto_en = 1; c.auto_timeout = 20;
        run_cont(c, TE_AUTO, 8);
        // level trigger, random backpressure, ARM_BUSY while running
        e.sink.set_backpressure(60, 3, 30);
        c = new_cfg(100, 300);
        c.trig_src = TS_LEVEL; c.level = 2000; c.hyst = 500; c.slope = SL_EITHER;
        run_cont(c, TE_LEVEL, 10, 1);
        // decimation + ramp source, forced by auto with SW source
        c = new_cfg(40, 60);
        c.trig_src = TS_SW; c.auto_en = 1; c.auto_timeout = 5;
        c.pattern = PAT_RAMP; c.decim_mode = DM_PEAK; c.decim_factor = 4;
        run_cont(c, TE_AUTO, 6);
        // big records
        e.sink.set_backpressure(80, 1, 50);
        c = new_cfg(D / 4, D / 4);
        c.trig_src = TS_LEVEL; c.level = -1000; c.hyst = 300; c.auto_en = 1; c.auto_timeout = 3000;
        run_cont(c, TE_ANY, 3);
    endtask
endclass
