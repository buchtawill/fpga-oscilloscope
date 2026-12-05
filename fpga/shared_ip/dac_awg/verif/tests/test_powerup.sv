// test_powerup: after reset the core selects the VCC reference (0111, the board's intended
// +-3.3 V range) and then writes OFFSET's reset value (2048 = 0 V at AOUT) with command 0011,
// within a few frame times, then stays quiet (idle code held, not
// re-sent). Also: OFFSET changes while idle send exactly one new idle frame each;
// STATUS / LAST_FRAME / FRAME_COUNT reflect it.
class test_powerup extends test_base;
    function new(env e);
        super.new(e);
        name = "test_powerup";
        timeout_us = 2000;
        skip_init = 1;
    endfunction

    virtual task run();
        logic [31:0] v;
        longint t_rst;
        int code;
        wait (e.pins.aresetn === 1'b1);
        t_rst = e.pins.cyc;
        e.wait_frames(2, 500);
        check(e.dac.frames.size() == 2, "two power-up frames");
        check(e.dac.frames[0].cmd == CMD_REF_VCC, $sformatf("power-up frame 0: cmd %b, expected 0111", e.dac.frames[0].cmd));
        check_upd(1, OFFSET_CODE_RESET, "power-up");
        check(OFFSET_CODE_RESET == 2048, "OFFSET reset = 2048 (0 V with the VCC reference)");
        check(e.dac.frames[1].cyc - t_rst < 150, $sformatf("power-up code %0d cycles after reset", e.dac.frames[1].cyc - t_rst));
        e.wait_clk(2000);
        check(e.dac.frames.size() == 2, $sformatf("%0d frames after power-up (expected 2)", e.dac.frames.size()));
        e.rd(A_LAST_FRAME, v);
        check(v == (fld(CMD_WU, LAST_FRAME_CMD_LSB, LAST_FRAME_CMD_MASK) | OFFSET_CODE_RESET), $sformatf("LAST_FRAME %h", v));
        e.rd(A_FRAME_COUNT, v); check(v == 2, $sformatf("FRAME_COUNT %0d", v));
        e.rd(A_STATUS, v);      check(v == STATUS_DAC_REF_VCC_MASK, $sformatf("STATUS %h", v));
        check(e.dac.ref_vcc && e.dac.vout() == 1.65, $sformatf("DAC vout %f V (VCC / 2 -> 0 V at AOUT)", e.dac.vout()));
        // idle OFFSET changes: one frame each (a write of the same value: none)
        repeat (10) begin
            int n0 = e.n_frames();
            code = $urandom_range(4095);
            e.wr(A_OFFSET, code);
            e.wait_quiet();
            check(e.n_frames() == n0 + 1, $sformatf("OFFSET %0d: %0d frames", code, e.n_frames() - n0));
            check_upd(e.n_frames() - 1, code, "idle offset");
            e.wr(A_OFFSET, code);
            e.wait_quiet();
            check(e.n_frames() == n0 + 1, "same OFFSET again: no frame");
        end
    endtask
endclass
