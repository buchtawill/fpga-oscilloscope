// test_trigger_ext: external trigger (TRIG_CFG.SOURCE = ext, rising edge of trig_in).
//   - edge in WAIT_FOR_TRIGGER: record triggers on the sample at the edge (ref model:
//     trigger word's window within the synchronizer / pipeline latency of the edge)
//   - edges during FILL are ignored; trig_in already high at ARM is not an edge
//   - a falling edge does not trigger
//   - holdoff: an edge inside the holdoff is ignored, a later one triggers
//   - with decimation (sample / average / peak) the edge is held until the next
//     decimated word; short (> 1 adc_clk period) pulses, asynchronous edge timing
//   - level crossings do not trigger in ext mode
class test_trigger_ext extends test_base;
    function new(env e);
        super.new(e);
        name = "test_trigger_ext";
        timeout_us = 30000;
    endfunction

    // trig_in edge at a random sub-cycle offset; returns the adc_monitor index
    task trig_edge(input bit level, output longint at, input int width_ns = 0);
        @(posedge e.pins.adc_clk);
        #($urandom_range(19000) / 1000.0);
        e.pins.trig_in = level;
        at = e.mon.now() + 1;
        if (width_ns > 0) begin
            #(width_ns);
            e.pins.trig_in = !level;
        end
    endtask

    // pre/post, decimation; edges: list of (delay in adc cycles before it, ignored?)
    task one(input acq_cfg c, input int dly_first, input bit start_high = 0, input bit fill_edge = 0,
             input int hold_edge_dly = -1, input int width_ns = 0);
        rec_exp x;
        record  r;
        longint at;
        int     W;
        W = e.rm.win_len(c);
        info($sformatf("ext: %s start_high %0d fill_edge %0d hold_edge %0d width %0d", c.sprint(),
                       start_high, fill_edge, hold_edge_dly, width_ns));
        e.pins.trig_in = start_high;
        e.wait_adc(10);
        configure(c);
        arm(c, TE_EXT, x);
        if (fill_edge) begin
            // edges during FILL (pre_len samples at W full-rate samples each): ignored
            e.wait_adc(20);
            if (start_high) begin trig_edge(0, at); e.wait_adc(5); end
            trig_edge(1, at); e.wait_adc(5); trig_edge(0, at);
            e.wait_adc(longint'(c.pre_len) * W + 40);
        end else if (start_high) begin
            e.wait_adc(longint'(c.pre_len) * W + 60);
            expect_no_packet(5, "trig_in high at ARM");
            trig_edge(0, at);                 // falling edge: no trigger
            e.wait_adc(30);
            expect_no_packet(2, "falling edge of trig_in");
        end else begin
            e.wait_adc(longint'(c.pre_len) * W + 40);
        end
        if (hold_edge_dly >= 0) begin
            e.wait_adc(hold_edge_dly);
            trig_edge(1, at, 30);             // inside the holdoff: ignored
            e.wait_adc(30);
            expect_no_packet(3, "edge inside the holdoff");
            e.wait_adc(longint'(c.holdoff) * W + 20);
        end
        expect_no_packet(1, "before the trigger edge");
        e.wait_adc(dly_first);
        trig_edge(1, at, width_ns);
        x.ext_edge = at;
        get_record(x, r, 3000);
        if (r != null) begin
            check(r.complete() && !r.forced() && !r.auto_trig(), $sformatf("ext record %s", r.sprint()));
            if (r.complete()) check_rec_regs(r);
        end
        if (width_ns == 0) e.pins.trig_in = 0;
        wait_idle("after ext record");
    endtask

    virtual task run();
        acq_cfg c;
        e.sink.set_backpressure(70, 2, 8);
        e.adc.set_sine(0.6, 193.0e3, 0.0);

        c = new_cfg(32, 32);   c.trig_src = TS_EXT;
        one(c, 10);
        one(c, 100, 1);                 // high at arm, falling edge, then a rising one
        c.pre_len = 0;
        one(c, 50, 1);                  // same with PRE_LEN 0 (trigger accepted at once)
        c.pre_len = 32;
        c.pre_len = 300;
        one(c, 7, 0, 1);                // edges during FILL ignored
        one(c, 7, 1, 1);                // high at arm, falling + rising edges during FILL
        c.pre_len = 0;  c.post_len = 50;
        one(c, 3, 0, 0, -1, 25);        // 25 ns pulse (just over 1 adc_clk period)
        c.pre_len = 16; c.holdoff = 200;
        one(c, 5, 0, 0, 20);            // edge in the holdoff ignored
        c.holdoff = 0;
        // decimation: the edge is applied to the next decimated word
        c.decim_mode = DM_SAMPLE; c.decim_factor = 37;
        one(c, $urandom_range(0, 80));
        c.decim_mode = DM_AVG;    c.avg_log2 = 5;   c.decim_factor = 0;
        one(c, $urandom_range(0, 80));
        c.decim_mode = DM_PEAK;   c.decim_factor = 12;  c.avg_log2 = 0;
        one(c, $urandom_range(0, 80), 0, 0, -1, 25);
        // level config present (crossings everywhere) but source = ext: only the edge fires
        c = new_cfg(64, 64);  c.trig_src = TS_EXT;  c.level = 0;  c.hyst = 100;  c.slope = SL_EITHER;
        one(c, 500);
        repeat (6) begin
            c = new_cfg();
            c.max_span = 1 << 13;
            if (!c.randomize() with { trig_src == TS_EXT; auto_en == 0; pattern == PAT_ADC; holdoff == 0;
                                      decim_mode != DM_SAMPLE -> decim_factor <= 64; })
                check(0, "randomize");
            one(c, $urandom_range(0, 300));
        end
    endtask
endclass
