// test_base.sv: base class of all tests (included into tb_pkg). A test extends it,
// sets `name` / `timeout_us` in new(), and overrides run(). tb_top calls env.init()
// (unless skip_init: reset release + power-up frame) and then run().
class test_base;
    env          e;
    string       name = "test_base";
    int unsigned timeout_us = 20000;
    bit          skip_init = 0;

    function new(env e);
        this.e = e;
    endfunction

    virtual task run();
    endtask

    function void check(input bit cond, input string msg);
        tb_check(cond, {name, ": ", msg});
    endfunction

    function void info(input string msg);
        $display("[%0t] %s: %s", $realtime, name, msg);
    endfunction

    // CTRL: enable (rising edge restarts) with a source
    task enable(input int src);
        e.wr(A_CTRL, fld(1, CTRL_ENABLE_LSB, CTRL_ENABLE_MASK) | fld(src, CTRL_SOURCE_LSB, CTRL_SOURCE_MASK));
    endtask
    task disable_gen(input int src = 0);
        e.wr(A_CTRL, fld(src, CTRL_SOURCE_LSB, CTRL_SOURCE_MASK));
    endtask

    task set_scale(input int gain_q13, input int offset);
        e.wr(A_GAIN, 32'(gain_q13) & GAIN_GAIN_Q13_MASK);
        e.wr(A_OFFSET, 32'(offset) & OFFSET_CODE_MASK);
    endtask

    // frame k (logged) must be a write + update of `code`
    function void check_upd(input int k, input int code, input string what);
        ltc2630_model::frame_t f;
        if (k >= e.dac.frames.size()) begin
            check(0, $sformatf("%s: frame %0d missing (%0d logged)", what, k, e.dac.frames.size()));
            return;
        end
        f = e.dac.frames[k];
        check(f.cmd == CMD_WU && f.code == code,
              $sformatf("%s: frame %0d cmd %b code %0d, expected 0011 code %0d", what, k, f.cmd, f.code, code));
    endfunction

    // random wavetable, loaded through WT_DATA
    task load_random_wt(input int kind = 0);
        logic [15:0] v[];
        int n = 1 << e.wt_depth_log2;
        v = new[n];
        foreach (v[i]) begin
            case (kind)
                0: v[i] = 16'($urandom());
                1: v[i] = 16'(i * 16 - 32768);   // ramp: entry i -> unique value
                default: v[i] = 16'(int'($floor(32767.0 * $sin(2.0 * 3.14159265358979 * i / n) + 0.5)));
            endcase
        end
        e.load_wt(v);
    endtask

    // DDS run: enable from quiet, take n frames, disable. Checks every code against the
    // reference (wavetable shadow + formula), the exact tick timing (requires fs below
    // the SPI frame rate: no overrun), and sync per frame. Returns with the SPI quiet
    // and the logs holding the run (+ the idle frame).
    task dds_run(input logic [31:0] rate, input logic [31:0] inc, input logic [31:0] ph0,
                 input int gain, input int offset, input int n);
        bit clip;
        logic [31:0] ph;
        e.wr(A_RATE_INC, rate);
        e.wr(A_PHASE_INC, inc);
        e.wr(A_PHASE_OFFSET, ph0);
        set_scale(gain, offset);
        e.wait_quiet();
        e.clear_logs();
        enable(SRC_DDS);
        e.wait_frames(n);
        disable_gen(SRC_DDS);
        e.wait_quiet();
        for (int k = 0; k < n; k++) begin
            ph = e.phase_k(ph0, inc, k);
            check_upd(k, ref_code(sx16(e.wt_at(ph)), gain, offset, clip),
                      $sformatf("dds rate %h inc %h ph0 %h gain %0d off %0d", rate, inc, ph0, gain, offset));
            if (k > 0 && k < e.dac.frames.size())
                check(e.dac.frames[k].cyc - e.dac.frames[0].cyc == e.tick_offset(k, rate),
                      $sformatf("dds timing: frame %0d at +%0d cycles, expected +%0d (rate %h)", k,
                                e.dac.frames[k].cyc - e.dac.frames[0].cyc, e.tick_offset(k, rate), rate));
            if (k < e.sync_q.size())
                check(e.sync_q[k] == !ph[31], $sformatf("sync after frame %0d: %b, phase %h", k, e.sync_q[k], ph));
        end
    endtask

    // frame period (aclk cycles) for the SPI_CFG reset values / given values
    function int frame_cycles(input int half = 1, input int gap = 2);
        if (half == 0) half = 1;
        if (gap == 0) gap = 1;
        return (2 * WORD_BITS + 1) * half + gap;
    endfunction
    // largest RATE_INC whose tick interval never undercuts the frame period
    function logic [31:0] max_rate(input int fc);
        return 32'((longint'(1) << 32) / fc);
    endfunction
endclass
