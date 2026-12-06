// test_test_src_patterns: every TEST_CTRL.PATTERN_SELECT value 0..7 and 11..15, no decimation,
// forced trigger, every word vs the ref model (pattern formulas, DDS phase search):
//   0 ADC, 1 constant (CONSTANT_CODE incl. -512 / +511, OR = 0), 2 ramp, 3 saw,
//   4 square, 5 triangle, 6 sine (TEST_AMPLITUDE, TEST_DC.OFFSET_CODES, PHASE_INC),
//   7 PRBS-15, 11..15 reserved = ADC passthrough (8..10 waveform generator: test_wavegen_*).
//   Saturation: DDS output beyond +-full scale (amplitude > 511 or offset) is
//   clamped to 511 / -512 and sets OR; OR only on clamped words; trailer ANY_OR /
//   OR count, IRQ_STATUS.OVR. Amplitude 0 = DC at the offset.
//   ADC_CTRL.OFFSET_BIN = 0 (no MSB inversion) on the ADC path.
class test_test_src_patterns extends test_base;
    function new(env e);
        super.new(e);
        name = "test_test_src_patterns";
        timeout_us = 30000;
    endfunction

    task one(input int pat, input int amp = 256, input int offs = 0, input int cst = 0, input int k = 41,
             input int pre = 32, input int post = 64, input int exp_or = -1);
        acq_cfg      c;
        record       r;
        logic [31:0] v;
        int          n_or, code;
        c = new_cfg(pre, post);
        c.pattern = pat;
        c.amp = amp;
        c.offs = offs;
        c.cst = cst;
        c.phase_k = k;
        info($sformatf("pattern %0d amp %0d offs %0d cst %0d k %0d", pat, amp, offs, cst, k));
        clear_irqs();
        arm_and_get_record(c, TE_FORCED, r, pre + $urandom_range(0, 30), 3000);
        if (r == null) return;
        check(r.complete() && r.smp.size() == pre + post, $sformatf("record %s", r.sprint()));
        n_or = 0;
        foreach (r.smp[i]) begin
            code = sval(r.smp[i]) / 64;
            if (r.smp[i][0]) begin
                n_or++;
                if (pat inside {[PAT_SAW:PAT_SINE]} && code != 511 && code != -512)
                    check(0, $sformatf("OR on an unclamped word %0d (code %0d)", i, code));
            end
            if (pat == PAT_CONST && r.smp[i] !== 16'(cst * 64)) begin
                check(0, $sformatf("constant word %0d = %h, expected %h", i, r.smp[i], 16'(cst * 64)));
                break;
            end
            if (pat == PAT_SQUARE && amp <= 511 && offs == 0 && code != amp && code != -amp) begin
                check(0, $sformatf("square word %0d code %0d, amplitude %0d", i, code, amp));
                break;
            end
        end
        if (exp_or == 0) check(n_or == 0, $sformatf("%0d OR words, expected none", n_or));
        if (exp_or == 1) check(n_or > 0, "no OR word, expected clipping");
        e.rd(A_IRQ_STATUS, v);
        check(v[IRQ_STATUS_OVR_LSB] == (n_or > 0), $sformatf("IRQ_STATUS.OVR %b with %0d OR words", v[IRQ_STATUS_OVR_LSB], n_or));
        wait_idle("after record");
    endtask

    virtual task run();
        logic [31:0] v;
        e.sink.set_backpressure(85, 1, 6);
        e.adc.set_sine(0.6, 193.0e3, 0.0);
        one(PAT_ADC);
        one(PAT_CONST, 256, 0, 0, 41, 32, 64, 0);
        one(PAT_CONST, 256, 0, 511, 41, 32, 64, 0);
        one(PAT_CONST, 256, 0, -512, 41, 32, 64, 0);
        one(PAT_CONST, 256, 0, -123, 41, 32, 64, 0);
        one(PAT_RAMP, 256, 0, 0, 41, 0, 2048, 0);     // two full ramp periods
        for (int p = PAT_SAW; p <= PAT_SINE; p++) begin
            one(p, 256, 0, 0, 41, 32, 64, 0);
            one(p, 511, 0, 0, 97, 32, 128, 0);        // full scale, no clipping
            one(p, 300, -200, 0, 13, 16, 256, -1);    // offset
            one(p, 900, 0, 0, 29, 16, 256, 1);        // clipping both sides
            one(p, 200, 400, 0, 61, 16, 256, 1);      // clipping through the offset
            one(p, 0, -77, 0, 41, 8, 16, 0);          // amplitude 0: DC at the offset
        end
        one(PAT_SINE, 4095, -2048, 0, 5, 8, 256, 1);  // extreme amplitude / offset
        one(PAT_SINE, 4095, 2047, 0, 7, 8, 256, 1);
        one(PAT_PRBS, 256, 0, 0, 41, 16, 512, 0);
        for (int p = 11; p <= 15; p++) one(p);         // reserved = ADC (8-10: test_wavegen_*)
        // ADC path with OFFSET_BIN = 0 (BFM still offset binary: MSB not inverted)
        e.wr(A_ADC_CTRL, 0);
        e.wait_aclk(200);
        one(PAT_ADC);
        e.wr(A_ADC_CTRL, ADC_CTRL_OFFSET_BIN_MASK);
        e.wait_aclk(200);
        one(PAT_ADC);
    endtask
endclass
