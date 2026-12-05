// test_dac_cfg: DAC_CFG commands. Reset state: VCC reference (0111 sent at power-up,
// STATUS.DAC_REF_VCC). REF_VCC 0 -> one 0110 frame, 1 -> one 0111 frame. PDOWN 1 -> one 0100 frame, then no frames while running (samples dropped,
// no OVERRUN), STATUS.DAC_PDOWN; PDOWN 0 -> the next update (sample or idle) powers the
// DAC up again. Both changed at once: reference first. Model output voltage follows.
class test_dac_cfg extends test_base;
    function new(env e);
        super.new(e);
        name = "test_dac_cfg";
        timeout_us = 20000;
    endfunction

    virtual task run();
        logic [31:0] v;
        int n0;
        logic [31:0] rmax = max_rate(frame_cycles());
        info("reference");
        e.rd(A_STATUS, v); check(v[STATUS_DAC_REF_VCC_LSB] && e.dac.ref_vcc, $sformatf("VCC reference after reset: STATUS %h", v));
        n0 = e.n_frames();
        e.wr(A_DAC_CFG, 0);
        e.wait_quiet();
        check(e.n_frames() == n0 + 1 && e.dac.frames[n0].cmd == CMD_REF_INT, "REF_VCC=0: one 0110 frame");
        e.rd(A_STATUS, v); check(!v[STATUS_DAC_REF_VCC_LSB], $sformatf("STATUS %h", v));
        check(!e.dac.ref_vcc && e.dac.vout() == 2048.0 / 4096.0 * 2.5, $sformatf("model vout %f", e.dac.vout()));
        e.wr(A_DAC_CFG, DAC_CFG_REF_VCC_MASK);
        e.wait_quiet();
        check(e.n_frames() == n0 + 2 && e.dac.frames[n0 + 1].cmd == CMD_REF_VCC, "REF_VCC=1: one 0111 frame");
        e.rd(A_STATUS, v); check(v[STATUS_DAC_REF_VCC_LSB], $sformatf("STATUS %h", v));
        check(e.dac.ref_vcc && e.dac.vout() == 2048.0 / 4096.0 * 3.3, $sformatf("model vout %f", e.dac.vout()));

        info("power down while running");
        load_random_wt(1);
        set_scale(8192, 2048);
        e.wr(A_PHASE_INC, 32'h0010_0000);
        e.wr(A_RATE_INC, rmax);
        e.wr(A_IRQ_STATUS, '1);
        enable(SRC_DDS);
        e.wait_frames(10);
        e.wr(A_DAC_CFG, DAC_CFG_PDOWN_MASK | DAC_CFG_REF_VCC_MASK);
        e.wait_quiet(300);                       // frames stop
        n0 = e.n_frames();
        check(e.dac.frames[n0 - 1].cmd == CMD_PD && e.dac.pdown && e.dac.vout() == 0.0, "last frame 0100, DAC down");
        e.rd(A_STATUS, v); check(v[STATUS_DAC_PDOWN_LSB] && v[STATUS_RUNNING_LSB], $sformatf("STATUS %h", v));
        e.wait_clk(2000);
        check(e.n_frames() == n0, "no frames while powered down");
        e.rd(A_IRQ_STATUS, v); check(!v[IRQ_STATUS_OVERRUN_LSB], $sformatf("no OVERRUN while down: %h", v));
        e.wr(A_DAC_CFG, DAC_CFG_REF_VCC_MASK);
        e.wait_frames(5);
        check(e.dac.frames[n0].cmd == CMD_WU && !e.dac.pdown, "PDOWN=0: update frames resume, DAC up");
        e.rd(A_STATUS, v); check(!v[STATUS_DAC_PDOWN_LSB], $sformatf("STATUS %h", v));
        disable_gen(SRC_DDS);
        e.wait_quiet();

        info("power down while idle, then both bits");
        n0 = e.n_frames();
        e.wr(A_DAC_CFG, DAC_CFG_PDOWN_MASK);     // power down + switch to the internal reference
        e.wait_quiet();
        check(e.n_frames() == n0 + 2 && e.dac.frames[n0].cmd == CMD_REF_INT && e.dac.frames[n0 + 1].cmd == CMD_PD,
              "both: 0110 then 0100");
        e.wr(A_OFFSET, 1000);                    // idle code change while down: nothing sent
        e.wait_quiet();
        check(e.n_frames() == n0 + 2, "no idle frame while down");
        e.wr(A_DAC_CFG, DAC_CFG_REF_VCC_MASK);   // power up, back to VCC
        e.wait_quiet();
        check(e.n_frames() == n0 + 4 && e.dac.frames[n0 + 2].cmd == CMD_REF_VCC, "release: 0111 first");
        check_upd(n0 + 3, 1000, "release: idle code powers up");
        check(!e.dac.pdown && e.dac.dac_reg == 1000, "model DAC up at 1000");

        info("power down + release, idle code unchanged");
        n0 = e.n_frames();
        e.wr(A_DAC_CFG, DAC_CFG_PDOWN_MASK | DAC_CFG_REF_VCC_MASK);
        e.wait_quiet();
        e.wr(A_DAC_CFG, DAC_CFG_REF_VCC_MASK);
        e.wait_quiet();
        check(e.n_frames() == n0 + 2 && e.dac.frames[n0].cmd == CMD_PD, "0100 then the idle update");
        check_upd(n0 + 1, 1000, "same idle code re-sent to power up");
        check(!e.dac.pdown, "model DAC up again");
    endtask
endclass
