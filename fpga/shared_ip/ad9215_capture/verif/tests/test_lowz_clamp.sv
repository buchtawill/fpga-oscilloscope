// test_lowz_clamp: CTRL.OHSHIT_LOWZ_CLAMP, LOWZ_CLAMP_OR_COUNT, ERR_STATUS.LOWZ_CLAMP.
// Exact OR pin sequences from the BFM analog queue (one value per conversion).
//   - off by default: a long over-range input fires nothing
//   - threshold N: runs of N-1 consecutive OR samples do not fire, a run of N does
//     (N = 1, 16, 200; N = 0 behaves as 1, see ad9215_lowz_det)
//   - firing: ERR_STATUS.LOWZ_CLAMP, k_50ohm forced to K_50OHM_ON (tb: 1) whatever
//     AFE.K_50OHM says, relay settle timer restarted (AFE_SETTLING), ERR irq
//   - forcing holds while the bit is set (AFE writes do not release it); a record armed
//     meanwhile carries the actual pin state (k_50ohm = 1) in its header AFE field
//   - release: W1C of the bit returns k_50ohm to AFE.K_50OHM (0 or 1)
//   - test-source OR (saturating pattern) does not fire it (raw ADC OR pin only)
//   - clamp disabled again: over range fires nothing
class test_lowz_clamp extends test_base;
    localparam real V_OVR = 1.25;   // > +FS (1 V)
    localparam real V_OK  = 0.1;

    function new(env e);
        super.new(e);
        name = "test_lowz_clamp";
        timeout_us = 20000;
    endfunction

    task set_clamp(input bit en, input int thr = -1);
        if (thr >= 0) e.wr(A_LOWZ_CLAMP_OR_COUNT, thr);
        e.wr(A_CTRL, en ? CTRL_OHSHIT_LOWZ_CLAMP_MASK : 0);
        e.wait_aclk(100);           // live config to adc_clk
    endtask

    // play runs of OR samples (lengths in `runs`, separated by `gap` in-range samples)
    // (alternating sign per run, starting negative when neg)
    task play(input int runs[$], input int gap = 3, input bit neg = 0);
        e.adc.push_analog(V_OK);
        foreach (runs[i]) begin
            repeat (runs[i]) e.adc.push_analog(((i % 2) ^ neg) ? -V_OVR : V_OVR);
            repeat (gap) e.adc.push_analog(V_OK);
        end
        while (e.adc.queue_size() > 0) e.wait_adc(1);     // (xsim: no wait() on a function call)
        e.wait_aclk(60);            // pipeline + pulse CDC
    endtask

    task expect_clamp(input bit fired, input string what, input bit afe_k50 = 0);
        logic [31:0] v, s;
        e.rd(A_ERR_STATUS, v);
        check(v[ERR_STATUS_LOWZ_CLAMP_LSB] == fired, $sformatf("%s: ERR_STATUS %h, LOWZ_CLAMP expected %0d", what, v, fired));
        check(e.pins.k_50ohm === (fired ? e.k50_on : afe_k50),
              $sformatf("%s: k_50ohm %b (clamp %0d, AFE.K_50OHM %0d)", what, e.pins.k_50ohm, fired, afe_k50));
        if (fired) begin
            read_status(s);
            check(s[STATUS_AFE_SETTLING_LSB], $sformatf("%s: settle timer not restarted, STATUS %h", what, s));
            check(e.pins.irq === 1'b1, $sformatf("%s: ERR irq", what));
        end
    endtask

    task release_clamp(input bit afe_k50 = 0);
        e.wr(A_ERR_STATUS, ERR_STATUS_LOWZ_CLAMP_MASK);
        e.wait_aclk(4);
        expect_clamp(0, "released", afe_k50);
    endtask

    virtual task run();
        acq_cfg c;
        rec_exp x;
        record  r;
        logic [31:0] v;
        e.sink.set_backpressure(90, 1, 4);
        e.wr(A_SETTLE_CYCLES, 1500);
        e.wr(A_IRQ_ENABLE, IRQ_ENABLE_ERR_MASK);
        e.adc.set_noise(0.0);
        e.adc.use_queue();

        // ---- off by default
        e.rd(A_CTRL, v);
        check(v[CTRL_OHSHIT_LOWZ_CLAMP_LSB] == 0, $sformatf("CTRL %h: clamp enabled after reset", v));
        play('{1000});
        expect_clamp(0, "clamp disabled (reset default)");

        // ---- threshold 16
        set_clamp(1, 16);
        play('{15, 15, 1, 15, 8}, 1);
        expect_clamp(0, "runs of 15 < 16");
        play('{16});
        expect_clamp(1, "run of 16");
        // AFE writes do not release it; a record armed now carries k_50ohm = 1
        e.wr(A_AFE, 0);
        e.wait_aclk(4);
        check(e.pins.k_50ohm === e.k50_on, "AFE write released the clamp");
        e.wait_aclk(1600);              // settle
        e.adc.set_sine(0.3, 211.0e3, 0.0);
        e.adc.set_noise(0.8);
        c = new_cfg(16, 16);
        configure(c);
        arm(c, TE_FORCED, x);
        check(x.afe[4] == e.k50_on, "expected header AFE with the clamp");
        e.wait_adc(60);
        force_trig();
        get_record(x, r);
        if (r != null) check(r.flags[4] == e.k50_on, $sformatf("header AFE %b: k_50ohm not shown clamped", r.flags[5:0]));
        wait_idle("record while clamped");
        release_clamp(0);
        // release with AFE.K_50OHM = 1
        e.adc.set_noise(0.0);
        e.adc.use_queue();
        e.wr(A_AFE, AFE_K_50OHM_MASK);
        e.wait_aclk(4);
        play('{40});
        expect_clamp(1, "run of 40", 1);
        release_clamp(1);
        e.wr(A_AFE, 0);

        // ---- threshold 1, 0 (= 1), 200
        set_clamp(1, 1);
        play('{1});
        expect_clamp(1, "threshold 1, run of 1");
        release_clamp();
        set_clamp(1, 0);
        play('{1});
        expect_clamp(1, "threshold 0 (as 1), run of 1");
        release_clamp();
        set_clamp(1, 200);
        play('{199, 199, 150}, 2);
        expect_clamp(0, "runs of 199 < 200");
        play('{200}, 3, 1);
        expect_clamp(1, "run of 200 (negative over range)");
        release_clamp();

        // ---- test-source OR does not fire it
        set_clamp(1, 4);
        e.adc.set_sine(0.3, 211.0e3, 0.0);
        c = new_cfg(32, 64);
        c.pattern = PAT_SQUARE; c.amp = 900; c.phase_k = 40;
        arm_and_get_record(c, TE_FORCED, r, 50);
        if (r != null) check(r.tor == r.smp.size(), $sformatf("saturating square: %0d OR words of %0d", r.tor, r.smp.size()));
        expect_clamp(0, "test-source OR");
        c.pattern = PAT_ADC;
        configure(c);

        // ---- disabled again
        set_clamp(0);
        e.adc.set_noise(0.0);
        e.adc.use_queue();
        play('{500});
        expect_clamp(0, "clamp disabled again");
        e.adc.set_noise(0.8);
        e.adc.set_sine(0.6, 193.0e3, 0.0);
        e.wr(A_IRQ_ENABLE, 0);
    endtask
endclass
