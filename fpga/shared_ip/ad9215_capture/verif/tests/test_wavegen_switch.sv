// test_wavegen_switch: waveform generator config changes while it runs (live config, no
// re-arm). A register is written after the pre-trigger fill, FORCE_TRIG ~600 samples later,
// so the change lands inside the record. The record must be config A up to one switch
// sample and config B from there on, at one common phase c (no glitch, no phase jump):
//   value changes (P2P, duty, offset; pattern 10 -> 8 -> 9: phase-coherent generators):
//     prefix and suffix at the same grid phase
//   PHASE_INC change: phase-continuous, ph_i = c + incA * min(i, s) + incB * max(i - s, 0)
// Header / trailer get the normal checks (samples by the split model only). Then records
// with pattern / frequency / legacy <-> generator changes between them (bit-exact).
class test_wavegen_switch extends test_base;
    function new(env e);
        super.new(e);
        name = "test_wavegen_switch";
        timeout_us = 40000;
    endfunction

    // sample word of a generator config at phase ph (no decimation)
    function bit [15:0] word(input acq_cfg c, input bit [31:0] ph);
        int code;
        bit ovr;
        e.rm.gen(c.kind(), ph, c.p2p, c.duty, c.offs, code, ovr);
        return 16'(code * 64) | 16'(ovr);
    endfunction

    function bit [31:0] ph_at(input longint c, input acq_cfg a, input acq_cfg b, input int s, input int i);
        if (i < s) return 32'((c << GRID_LOG2) + longint'(i) * a.inc());
        return 32'((c << GRID_LOG2) + longint'(s) * a.inc() + longint'(i - s) * b.inc());
    endfunction

    // record = A [0, s) + B [s, n) at one phase c; returns the switch index (-1: none)
    function int split(input record r, input acq_cfg a, input acq_cfg b);
        int     n, m, s;
        bit     ok;
        n = r.smp.size();
        for (longint c = 0; c < (64'sd1 << (32 - GRID_LOG2)); c++) begin
            m = 0;
            while (m < n && word(a, ph_at(c, a, a, n, m)) === r.smp[m]) m++;
            if (m < 16 || m == n) continue;                 // prefix must identify c
            // A and B may agree on a few samples before the real switch: try s <= m
            for (s = m; s >= m - 64 && s > 0; s--) begin
                ok = 1;
                for (int i = s; i < n && ok; i++)
                    if (word(b, ph_at(c, a, b, s, i)) !== r.smp[i]) ok = 0;
                if (ok) break;
            end
            // (a square may fit at several neighbouring grid phases: first fit wins;
            // s is the latest sample where the switch can be, A and B may agree before it)
            if (ok && s > 0) return s;
        end
        return -1;
    endfunction

    // A configured, ARM, write `a_reg` = `val` after the fill, force; B = expected config after
    task mid(input acq_cfg a, input acq_cfg b, input logic [7:0] a_reg, input logic [31:0] val,
             input string what);
        rec_exp x;
        record  r;
        int     s;
        info($sformatf("mid-record change: %s", what));
        configure(a);
        arm(a, TE_FORCED, x);
        x.check_samples = 0;
        wait_state(ACQ_WAIT, what);
        e.wr(a_reg, val);
        e.wait_adc(600);
        force_trig();
        get_record(x, r);
        if (r == null) return;
        check(r.complete() && r.smp.size() == a.pre_len + a.post_len, $sformatf("%s: record %s", what, r.sprint()));
        s = split(r, a, b);
        check(s > 0, $sformatf("%s: record is not config A then config B at one phase", what));
        if (s > 0) info($sformatf("%s: switch at sample %0d of %0d", what, s, r.smp.size()));
    endtask

    virtual task run();
        acq_cfg a, b;
        record  r;
        e.sink.set_backpressure(85, 1, 6);
        // ---- mid-record value changes
        a = wg_cfg(PAT_SIN2, 300, 0, 13, 32768, 2000, 400);
        b = a.copy();  b.p2p = 900;
        mid(a, b, A_TEST_P2P, 900, "sine P2P 300 -> 900");
        a = wg_cfg(PAT_SIN2, 600, 0, 16, 32768, 2000, 400);
        b = a.copy();  b.pattern = PAT_SQD;
        mid(a, b, A_TEST_CTRL, PAT_SQD, "pattern sine -> square (phase-coherent)");
        a = b.copy();
        b = a.copy();  b.pattern = PAT_TRI2;
        mid(a, b, A_TEST_CTRL, PAT_TRI2, "pattern square -> triangle (phase-coherent)");
        a = wg_cfg(PAT_SQD, 500, 0, 8, 16384, 2000, 400);
        b = a.copy();  b.duty = 49152;
        mid(a, b, A_TEST_DUTY, 49152, "square duty 25 % -> 75 %");
        a = wg_cfg(PAT_TRI2, 500, -100, 8, 32768, 2000, 400);
        b = a.copy();  b.offs = 200;
        mid(a, b, A_TEST_DC, fld(200, TEST_DC_OFFSET_CODES_LSB, TEST_DC_OFFSET_CODES_MASK) |
                             fld(a.cst, TEST_DC_CONSTANT_CODE_LSB, TEST_DC_CONSTANT_CODE_MASK),
            "triangle offset -100 -> 200 (clips)");
        // ---- mid-record frequency change: phase-continuous
        a = wg_cfg(PAT_SIN2, 800, 0, 8, 32768, 2000, 400);
        b = a.copy();  b.phase_k = 40;
        mid(a, b, A_TEST_PHASE_INC, 32'(b.inc()), "sine PHASE_INC 8 -> 40 grid steps");
        a = wg_cfg(PAT_SQD, 800, 0, 50, 20000, 2000, 400);
        b = a.copy();  b.phase_k = 7;
        mid(a, b, A_TEST_PHASE_INC, 32'(b.inc()), "square PHASE_INC 50 -> 7 grid steps");
        // ---- changes between records (no reset; bit-exact model per record)
        wg_record(wg_cfg(PAT_SIN2, 1000, 0, 21), r);
        a = wg_cfg(PAT_TRI2, 1000, 0, 3);
        wg_record(a, r);
        a = new_cfg(64, 448);                    // legacy ROM sine, then the table one
        a.pattern = PAT_SINE;   a.amp = 400;   a.phase_k = 21;
        wg_record(a, r);
        wg_record(wg_cfg(PAT_SIN2, 800, 0, 21), r);
        a = new_cfg(64, 448);                    // ADC passthrough in between
        clear_irqs();
        arm_and_get_record(a, TE_FORCED, r, 200);
        wg_record(wg_cfg(PAT_SQD, 200, 50, 99, 5000), r);
    endtask
endclass
