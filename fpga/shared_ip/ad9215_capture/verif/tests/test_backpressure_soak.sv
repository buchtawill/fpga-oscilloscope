// test_backpressure_soak: many records with a fully random acq_cfg (constraints in
// tb_pkg::acq_cfg: lengths up to the full ring, all decimation modes, level / SW
// trigger, auto, holdoff, every test pattern and the ADC) under heavy random TREADY
// (ready 15..70 %, stall bursts up to 200 cycles, re-randomized per record), random
// BFM input (sine / triangle / square, amplitude, frequency). Every record goes through
// the full ref-model check (header, every sample, trigger rules, trailer, REC_*).
// Level triggers that never fire are forced after a timeout (then the record is FORCED).
// +SOAK_N=<n> sets the number of records (default 40).
class test_backpressure_soak extends test_base;
    function new(env e);
        super.new(e);
        name = "test_backpressure_soak";
        timeout_us = 150000;
    endfunction

    virtual task run();
        acq_cfg c;
        record  r;
        int     n, nlev, nforced, nauto;
        real    amp, f;
        if (!$value$plusargs("SOAK_N=%d", n)) n = 40;
        nlev = 0; nforced = 0; nauto = 0;
        for (int i = 0; i < n; i++) begin
            e.sink.set_backpressure($urandom_range(15, 70), $urandom_range(0, 5), $urandom_range(0, 200));
            amp = 0.2 + real'($urandom_range(0, 900)) / 1000.0;      // up to 1.1 V: clips (OR)
            f   = 20.0e3 + real'($urandom_range(0, 1000)) * 1.0e3;
            case ($urandom_range(0, 2))
                0: e.adc.set_sine(amp, f, 0.0);
                1: e.adc.set_triangle(amp, f, 0.0);
                default: e.adc.set_square(amp, f, 0.0);
            endcase
            c = new_cfg();
            c.max_span = 1 << 14;
            if (!c.randomize()) check(0, "randomize");
            info($sformatf("record %0d: %s (BFM %0.2f V %0.0f Hz)", i, c.sprint(), amp, f));
            if (c.trig_src == TS_SW && !c.auto_en) begin
                arm_and_get_record(c, TE_FORCED, r,
                                   longint'(c.pre_len) * int'(c.span_per_word() + 1.0) + $urandom_range(0, 2000), 6000);
            end else begin
                arm_force_fallback(c, TE_ANY, r, 1500, 6000);
            end
            if (r != null) begin
                if (r.forced()) nforced++;
                else if (r.auto_trig()) nauto++;
                else nlev++;
            end
            wait_idle($sformatf("after record %0d", i), 400000);
        end
        info($sformatf("%0d records: %0d level, %0d auto, %0d forced; %0d beats", n, nlev, nauto, nforced, e.sink.beats));
    endtask
endclass
