// test_dc: SOURCE 0 (DC_VALUE) through gain / offset / rounding / saturation. RATE_INC 0,
// so ENABLE sends exactly one sample (the restart tick); disabling returns to the idle
// code (OFFSET). Corner cases (s = -32768 / 32767, gain +-max, 0, offsets 0 / 4095,
// rounding ties) plus random values. CLIP (IRQ_STATUS) set exactly when the reference
// saturates; irq pin follows IRQ_ENABLE.CLIP.
class test_dc extends test_base;
    function new(env e);
        super.new(e);
        name = "test_dc";
        timeout_us = 20000;
    endfunction

    task one(input int s, input int g, input int off);
        bit clip;
        int exp, n0;
        logic [31:0] v;
        e.wr(A_RATE_INC, 0);
        e.wr(A_DC_VALUE, 32'(s) & DC_VALUE_VALUE_Q15_MASK);
        set_scale(g, off);
        e.wr(A_IRQ_STATUS, '1);
        e.wait_quiet();
        n0 = e.n_frames();
        exp = ref_code(s, g, off, clip);
        enable(SRC_DC);
        e.wait_quiet();
        // one sample; if it equals the idle code it is still sent (a sample, not idle)
        check(e.n_frames() == n0 + 1, $sformatf("s %0d g %0d off %0d: %0d frames after ENABLE", s, g, off, e.n_frames() - n0));
        check_upd(n0, exp, $sformatf("dc s %0d g %0d off %0d", s, g, off));
        e.rd(A_IRQ_STATUS, v);
        check(v[IRQ_STATUS_CLIP_LSB] == clip, $sformatf("s %0d g %0d off %0d: CLIP %b expected %b", s, g, off, v[IRQ_STATUS_CLIP_LSB], clip));
        check(e.pins.irq == clip, $sformatf("irq pin %b, CLIP %b (enabled)", e.pins.irq, clip));
        disable_gen();
        e.wait_quiet();
        if (exp != off) begin
            check(e.n_frames() == n0 + 2, "disable: idle frame");
            check_upd(n0 + 1, off, "idle after disable");
        end else
            check(e.n_frames() == n0 + 1, "disable: DAC already holds the idle code, no frame");
    endtask

    virtual task run();
        int sv[] = '{-32768, -32767, -1, 0, 1, 32767, 16384, -16384};
        int gv[] = '{8192, -8192, 0, 1, -1, 131071, -131072, 4096, 8191};
        int ov[] = '{0, 2048, 2703, 4095};
        e.wr(A_IRQ_ENABLE, IRQ_ENABLE_CLIP_MASK);
        info("corners");
        foreach (sv[i]) foreach (gv[j]) one(sv[i], gv[j], ov[(i + j) % 4]);
        // rounding ties: s * g = odd multiple of 2^16 -> rounds up (floor(x + 1/2))
        one(1, 65536, 100);     // +0.5 -> 101
        one(-1, 65536, 100);    // -0.5 -> 100
        one(3, 65536, 100);     // +1.5 -> 102
        one(-3, 65536, 100);    // -1.5 -> 99
        info("random");
        repeat (60) one(sx16($urandom()), sx18($urandom()), $urandom_range(4095));
    endtask
endclass
