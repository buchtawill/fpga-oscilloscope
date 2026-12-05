// test_stream: SOURCE 2 (AXIS). One word popped per sample tick. A: source always valid:
// frames = the words in order, no underflow. B: the source runs dry: UNDERFLOW (flag,
// ERR_COUNT, irq), the last word is held. C: random TVALID gaps: every frame is either
// the next word in order or a repeat of the previous one, repeats == ERR_COUNT.UNDERFLOW
// increments. TREADY only in stream mode while running (SVA a_tready).
class test_stream extends test_base;
    function new(env e);
        super.new(e);
        name = "test_stream";
        timeout_us = 60000;
    endfunction

    function int code_of(input logic [15:0] w);
        bit clip;
        return ref_code(sx16(w), 8192, 2048, clip);
    endfunction

    // check frames [0, n) against src.sent with repeats; returns the repeat count
    // (before the first word of a run the core holds the last word of the previous run: prev)
    logic [15:0] prev = '0;
    function int check_seq(input int n);
        int j = 0, reps = 0;
        for (int k = 0; k < n; k++) begin
            ltc2630_model::frame_t f = e.dac.frames[k];
            if (j < e.src.sent.size() && f.code == code_of(e.src.sent[j])) j++;
            else if (f.code == code_of((j > 0) ? e.src.sent[j - 1] : prev)) reps++;
            else begin
                check(0, $sformatf("stream frame %0d code %0d: neither word %0d nor a repeat", k, f.code, j));
                return reps;
            end
        end
        check(j == e.src.sent.size(), $sformatf("stream: %0d words consumed, %0d played", e.src.sent.size(), j));
        if (e.src.sent.size() > 0) prev = e.src.sent[$];
        return reps;
    endfunction

    // distinct consecutive words, codes distinct too (step > 16 LSB of Q15 = 1 code)
    task push_words(input int n);
        int x = $urandom_range(60000) - 30000;
        repeat (n) begin
            x += ($urandom_range(1) ? 1 : -1) * ($urandom_range(2000) + 64);
            if (x > 32000 || x < -32000 || (x > -64 && x < 64)) x = 1000;   // never the idle code 2048
            e.src.q.push_back(16'(x));
        end
    endtask

    virtual task run();
        logic [31:0] v, u0;
        int n, reps;
        logic [31:0] rmax = max_rate(frame_cycles());
        set_scale(8192, 2048);
        e.wr(A_RATE_INC, rmax / 2);
        e.wr(A_IRQ_ENABLE, IRQ_ENABLE_UNDERFLOW_MASK);

        info("A: always valid");
        e.src.valid_pct = 100;
        push_words(200);
        e.wait_quiet();
        e.clear_logs();
        e.src.sent.delete();
        enable(SRC_STREAM);
        e.wait_frames(150);
        disable_gen(SRC_STREAM);
        e.wait_quiet();
        n = e.n_frames() - 1;   // minus the idle frame
        check_upd(n, 2048, "idle after stream");
        reps = check_seq(n);
        check(reps == 0, $sformatf("A: %0d repeats", reps));
        e.rd(A_ERR_COUNT, v);
        check(fget(v, ERR_COUNT_UNDERFLOW_LSB, ERR_COUNT_UNDERFLOW_MASK) == 0, $sformatf("A: ERR_COUNT %h", v));
        check(e.pins.irq === 1'b0, "A: no irq");

        info("B: run dry");
        e.src.q.delete();
        push_words(20);
        e.clear_logs();
        e.src.sent.delete();
        enable(SRC_STREAM);
        e.wait_frames(40);
        disable_gen(SRC_STREAM);
        e.wait_quiet();
        n = e.n_frames() - 1;
        reps = check_seq(n);
        check(reps == n - 20, $sformatf("B: %0d repeats of %0d frames", reps, n));
        e.rd(A_ERR_COUNT, v);
        check(fget(v, ERR_COUNT_UNDERFLOW_LSB, ERR_COUNT_UNDERFLOW_MASK) == reps, $sformatf("B: ERR_COUNT %h, %0d repeats", v, reps));
        e.rd(A_IRQ_STATUS, v);
        check(v[IRQ_STATUS_UNDERFLOW_LSB] && e.pins.irq === 1'b1, $sformatf("B: IRQ_STATUS %h irq %b", v, e.pins.irq));
        e.wr(A_IRQ_STATUS, '1);

        info("C: random gaps");
        e.rd(A_ERR_COUNT, u0);
        e.src.valid_pct = 1;   // offers rarely: ~1/3 of the ticks (every ~100 cycles) find no word
        push_words(300);
        e.clear_logs();
        e.src.sent.delete();
        enable(SRC_STREAM);
        e.wait_frames(250);
        disable_gen(SRC_STREAM);
        e.wait_quiet();
        n = e.n_frames() - 1;
        reps = check_seq(n);
        e.rd(A_ERR_COUNT, v);
        check(fget(v, ERR_COUNT_UNDERFLOW_LSB, ERR_COUNT_UNDERFLOW_MASK) - fget(u0, ERR_COUNT_UNDERFLOW_LSB, ERR_COUNT_UNDERFLOW_MASK) == reps,
              $sformatf("C: ERR_COUNT %h -> %h, %0d repeats", u0, v, reps));
        check(reps > 0 && reps < n, $sformatf("C: %0d repeats of %0d (expect some of each)", reps, n));
        e.src.valid_pct = 100;
    endtask
endclass
