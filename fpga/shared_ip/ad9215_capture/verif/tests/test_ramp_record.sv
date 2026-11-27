// test_ramp_record: ramp test pattern, software trigger (FORCE_TRIG). Record lengths
// from 1 sample to the full ring (PRE_LEN 0, POST_LEN 1, PRE + POST = depth), force
// in FILL and in WAIT. Checks (besides the ref model): ramp continuity (+1 code per
// sample, wraps), FORCED flag, REC_DONE / TRIG interrupt status, REC_* registers.
class test_ramp_record extends test_base;
    function new(env e);
        super.new(e);
        name = "test_ramp_record";
        timeout_us = 30000;
    endfunction

    task one(input int pre, input int post, input int force_after);
        acq_cfg      c;
        record       r;
        logic [31:0] v;
        c = new_cfg(pre, post);
        c.pattern = PAT_RAMP;
        info($sformatf("pre %0d post %0d force after %0d", pre, post, force_after));
        arm_and_get_record(c, TE_FORCED, r, force_after, 5000);
        if (r == null) return;
        check(r.complete() && r.smp.size() == pre + post, $sformatf("record incomplete: %s", r.sprint()));
        for (int i = 1; i < r.smp.size(); i++)
            if (r.smp[i][15:6] != r.smp[i - 1][15:6] + 10'd1 || r.smp[i][5:0] != 0) begin
                check(0, $sformatf("ramp break at sample %0d: %h -> %h", i, r.smp[i - 1], r.smp[i]));
                break;
            end
        e.rd(A_IRQ_STATUS, v);
        check(v[IRQ_STATUS_REC_DONE_LSB] && v[IRQ_STATUS_TRIG_LSB] && !v[IRQ_STATUS_OVR_LSB],
              $sformatf("IRQ_STATUS %h after a record", v));
        e.wr(A_IRQ_STATUS, IRQ_STATUS_REC_DONE_MASK | IRQ_STATUS_TRIG_MASK | IRQ_STATUS_OVR_MASK);
        wait_idle("after record");
    endtask

    virtual task run();
        int D;
        D = e.depth;
        e.sink.set_backpressure(70, 2, 20);
        one(64, 64, 300);
        one(0, 1, 0);           // shortest record, force before / at arm
        one(0, D, 10);
        one(D - 1, 1, 50);      // force during FILL: fires on the first WAIT sample
        one(D / 2, D / 2, D);   // full ring, force in WAIT
        one(1, D - 1, 2 * D);
        repeat (4) begin
            int post;
            post = $urandom_range(1, D);
            one($urandom_range(0, D - post), post, $urandom_range(0, 3 * D));
        end
    endtask
endclass
