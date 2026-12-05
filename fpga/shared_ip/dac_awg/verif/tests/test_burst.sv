// test_burst: BURST_COUNT = N stops the DDS after the N-th phase wrap. The sample whose
// phase step wraps is the last one played; then the idle code (OFFSET), STATUS.RUNNING 0,
// BURST_DONE 1, IRQ_STATUS.BURST_DONE + irq. RESTART replays the same burst; W1C clears irq.
class test_burst extends test_base;
    function new(env e);
        super.new(e);
        name = "test_burst";
        timeout_us = 40000;
    endfunction

    // number of samples played for N wraps from ph0 with inc
    function int n_played(input logic [31:0] ph0, input logic [31:0] inc, input int n_wraps);
        logic [32:0] ph = {1'b0, ph0};
        int k = 0, w = 0;
        while (w < n_wraps) begin
            ph = {1'b0, ph[31:0]} + {1'b0, inc};
            k++;
            if (ph[32]) w++;
        end
        return k;
    endfunction

    task burst(input logic [31:0] inc, input logic [31:0] ph0, input int n_wraps, input bit use_restart);
        logic [31:0] v;
        bit clip;
        int np = n_played(ph0, inc, n_wraps);
        e.wr(A_PHASE_INC, inc);
        e.wr(A_PHASE_OFFSET, ph0);
        e.wr(A_BURST_COUNT, n_wraps);
        e.wr(A_IRQ_STATUS, '1);
        e.wait_quiet();
        e.clear_logs();
        if (use_restart) e.wr(A_CTRL, fld(1, CTRL_ENABLE_LSB, CTRL_ENABLE_MASK) |
                                      fld(SRC_DDS, CTRL_SOURCE_LSB, CTRL_SOURCE_MASK) | CTRL_RESTART_MASK);
        else             enable(SRC_DDS);
        e.wait_quiet(400, 4000000);
        info($sformatf("inc %h ph0 %h wraps %0d: %0d frames, expected %0d samples + idle", inc, ph0, n_wraps, e.n_frames(), np));
        for (int k = 0; k < np; k++)
            check_upd(k, ref_code(sx16(e.wt_at(e.phase_k(ph0, inc, k))), 8192, 2048, clip), "burst sample");
        // then the idle code, unless the last sample already was that code
        if (ref_code(sx16(e.wt_at(e.phase_k(ph0, inc, np - 1))), 8192, 2048, clip) != 2048) begin
            check(e.n_frames() == np + 1, $sformatf("burst: %0d frames, expected %0d samples + 1 idle", e.n_frames(), np));
            check_upd(np, 2048, "idle after burst");
        end else
            check(e.n_frames() == np, $sformatf("burst: %0d frames, expected %0d samples (last = idle code)", e.n_frames(), np));
        e.rd(A_STATUS, v);
        check(!v[STATUS_RUNNING_LSB] && v[STATUS_BURST_DONE_LSB], $sformatf("STATUS after burst %h", v));
        e.rd(A_IRQ_STATUS, v);
        check(v[IRQ_STATUS_BURST_DONE_LSB], $sformatf("IRQ_STATUS after burst %h", v));
        check(e.pins.irq === 1'b1, "irq after burst");
        e.wr(A_IRQ_STATUS, IRQ_STATUS_BURST_DONE_MASK);
        e.wait_clk(3);
        check(e.pins.irq === 1'b0, "irq after W1C");
    endtask

    virtual task run();
        logic [31:0] rmax = max_rate(frame_cycles());
        load_random_wt(1);
        set_scale(8192, 2048);
        e.wr(A_RATE_INC, rmax);
        e.wr(A_IRQ_ENABLE, IRQ_ENABLE_BURST_DONE_MASK);
        burst(32'h1000_0000, 0, 1, 0);              // 16 samples
        burst(32'h1000_0000, 0, 1, 1);              // RESTART while enabled + done: same burst
        burst(32'h1000_0000, 32'h0800_0000, 2, 1);  // partial first period
        burst(32'h0555_5555, 32'hFFFF_FFF0, 3, 1);  // wrap after the first sample
        burst(32'hC000_0000, 0, 5, 1);              // several wraps in a row
        repeat (6) burst(($urandom_range(32'h2000_0000) | 32'h0100_0000), $urandom(), $urandom_range(4, 1), 1);
        // stays done until RESTART / re-enable; disable + enable also replays
        disable_gen(SRC_DDS);
        burst(32'h1000_0000, 0, 2, 0);
        e.wr(A_BURST_COUNT, 0);
        disable_gen(SRC_DDS);
    endtask
endclass
