// test_overrun: pacer faster than the SPI frame rate. Ramp wavetable (entry -> unique
// code) so every frame names its sample index. Frames are back-to-back (exactly one
// frame period apart), indices strictly increase, the newest sample wins, and the
// dropped samples (sum of index gaps - 1) == ERR_COUNT.OVERRUN increments; OVERRUN flag
// + irq. Then a rate exactly at the frame rate: no overrun.
class test_overrun extends test_base;
    function new(env e);
        super.new(e);
        name = "test_overrun";
        timeout_us = 30000;
    endfunction

    virtual task run();
        logic [31:0] v, u0, rate;
        int fc = frame_cycles();
        int drops, last, idx, n;
        logic [31:0] rate_list[];
        // <= 30 frames per run: sample indices stay < 2048, so the idle code (2048) is unique
        rate_list = '{max_rate(fc) * 2, max_rate(fc) + 32'h0100_0000, 32'hFFFF_FFFF, max_rate(fc), max_rate(fc) - 1};
        load_random_wt(1);                       // wt[i] = i*16 - 32768
        set_scale(8192, 2048);                   // code = (i*16 - 32768)/16 + 2048 = i (rounded)
        e.wr(A_PHASE_INC, 32'h0010_0000);        // +1 entry per sample (4096 / period)
        e.wr(A_PHASE_OFFSET, 0);
        e.wr(A_IRQ_ENABLE, IRQ_ENABLE_OVERRUN_MASK);
        foreach (rate_list[r]) begin
            rate = rate_list[r];
            e.wr(A_RATE_INC, rate);
            e.wr(A_IRQ_STATUS, '1);
            e.rd(A_ERR_COUNT, u0);
            e.wait_quiet();
            e.clear_logs();
            enable(SRC_DDS);
            e.wait_frames(30);
            disable_gen(SRC_DDS);
            e.wait_quiet();
            n = e.n_frames() - 1;                 // the last frame is the idle code
            check_upd(n, 2048, "idle after the run");
            drops = 0; last = -1;
            for (int k = 0; k < n; k++) begin
                idx = e.dac.frames[k].code;
                if (k == 0) check(idx == 0, $sformatf("first sample index %0d", idx));
                else begin
                    check(idx > last, $sformatf("rate %h: frame %0d index %0d after %0d", rate, k, idx, last));
                    drops += idx - last - 1;
                    if (k < n - 1)
                        check(e.dac.frames[k].cyc - e.dac.frames[k - 1].cyc >= fc,
                              $sformatf("frame spacing %0d < %0d", e.dac.frames[k].cyc - e.dac.frames[k - 1].cyc, fc));
                end
                last = idx;
            end
            e.rd(A_ERR_COUNT, v);
            check(fget(v, ERR_COUNT_OVERRUN_LSB, ERR_COUNT_OVERRUN_MASK) - fget(u0, ERR_COUNT_OVERRUN_LSB, ERR_COUNT_OVERRUN_MASK) == drops,
                  $sformatf("rate %h: ERR_COUNT.OVERRUN %h -> %h, %0d samples dropped", rate, u0, v, drops));
            e.rd(A_IRQ_STATUS, v);
            check(v[IRQ_STATUS_OVERRUN_LSB] == (drops > 0) && e.pins.irq == (drops > 0),
                  $sformatf("rate %h: IRQ_STATUS %h irq %b, %0d drops", rate, v, e.pins.irq, drops));
            info($sformatf("rate %h: %0d frames, %0d dropped", rate, n, drops));
            if (rate > max_rate(fc)) check(drops > 0, "faster than the frame rate must drop");
            else                     check(drops == 0, "at / below the frame rate: no drops");
        end
    endtask

endclass
