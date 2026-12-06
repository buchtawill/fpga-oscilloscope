// test_errors: every ERR_STATUS bit (sticky, W1C), IRQ_STATUS.ERR (= OR of ERR_STATUS,
// read-only) and the ERR interrupt (IRQ_ENABLE.ERR -> irq pin).
//   CFG        ARM with POST_LEN 0, PRE + POST = depth + 1, PRE_LEN 0xFFFFFFFF (no
//              32-bit wrap of the sum); PRE + POST = depth is accepted. A pending ARM
//              whose config became invalid before the settle ended is rejected too.
//   DECIM_CFG  peak with DECIM_FACTOR 0 / 1, AVG_COUNT_LOG2 11 / 15, DECIM_MODE 3
//   ARM_BUSY   ARM while armed, while an ARM is pending, during the readout; the
//              running record is unaffected
//   AFE_WRITE  AFE written during an acquisition (record keeps the AFE tag of the
//              ARM); not set by AFE writes while idle
//   LOWZ_CLAMP clamp fired (BFM over range with the clamp enabled)
// Rejected ARMs start nothing (no packet, ACQ_STATE idle).
class test_errors extends test_base;
    function new(env e);
        super.new(e);
        name = "test_errors";
        timeout_us = 20000;
    endfunction

    task irq_pin(input bit exp, input string what);
        e.wait_aclk(4);
        check(e.pins.irq === exp, $sformatf("%s: irq pin %b, expected %b", what, e.pins.irq, exp));
    endtask

    // ARM with the current registers; it must be rejected with `bits`
    task reject(input logic [31:0] bits, input string what);
        logic [31:0] s;
        e.ctrl_pulse(CTRL_ARM_MASK);
        e.wait_aclk(20);
        read_status(s);
        check(acq_state(s) == ACQ_IDLE && !s[STATUS_BUSY_LSB] && !s[STATUS_ARM_PENDING_LSB],
              $sformatf("%s: core started (STATUS %h)", what, s));
        irq_pin(1, what);
        expect_err(bits, what);
        irq_pin(0, {what, " (cleared)"});
        expect_no_packet(5, what);
    endtask

    virtual task run();
        acq_cfg      c;
        rec_exp      x;
        record       r;
        logic [31:0] v, s;
        e.adc.set_sine(0.6, 193.0e3, 0.0);
        e.sink.set_backpressure(80, 1, 10);
        e.wr(A_IRQ_ENABLE, IRQ_ENABLE_ERR_MASK);
        expect_err(0, "start");
        irq_pin(0, "start");

        // ---- CFG
        c = new_cfg(16, 0);   configure(c);  reject(ERR_STATUS_CFG_MASK, "POST_LEN 0");
        c = new_cfg(e.depth / 2 + 1, e.depth / 2);  configure(c);  reject(ERR_STATUS_CFG_MASK, "PRE + POST = depth + 1");
        c = new_cfg(0, e.depth + 1);  configure(c);  reject(ERR_STATUS_CFG_MASK, "POST_LEN = depth + 1");
        c = new_cfg(0, 2);  c.pre_len = 32'hFFFF_FFFF;  configure(c);  reject(ERR_STATUS_CFG_MASK, "PRE_LEN 0xFFFFFFFF");
        c = new_cfg(16, 16);  c.decim_mode = DM_PEAK;  c.decim_factor = 1;  c.post_len = 0;  configure(c);
        e.ctrl_pulse(CTRL_ARM_MASK);
        e.rd(A_ERR_STATUS, v);
        check(v[ERR_STATUS_CFG_LSB], $sformatf("length and decimation both invalid: ERR_STATUS %h (CFG expected)", v));
        e.wr(A_ERR_STATUS, v);
        // boundary: PRE + POST = depth is fine
        c = new_cfg(e.depth / 2, e.depth / 2);  c.pattern = PAT_RAMP;
        arm_and_get_record(c, TE_FORCED, r, e.depth / 2 + 20);
        expect_err(0, "PRE + POST = depth");

        // ---- DECIM_CFG
        c = new_cfg(16, 16);  c.decim_mode = DM_PEAK;  c.decim_factor = 0;  configure(c);  reject(ERR_STATUS_DECIM_CFG_MASK, "peak, DECIM_FACTOR 0");
        c.decim_factor = 1;   configure(c);  reject(ERR_STATUS_DECIM_CFG_MASK, "peak, DECIM_FACTOR 1");
        c.decim_mode = DM_AVG; c.decim_factor = 0; c.avg_log2 = 11; configure(c); reject(ERR_STATUS_DECIM_CFG_MASK, "AVG_COUNT_LOG2 11");
        c.avg_log2 = 15;      configure(c);  reject(ERR_STATUS_DECIM_CFG_MASK, "AVG_COUNT_LOG2 15");
        c.decim_mode = 3;     c.avg_log2 = 0; configure(c); reject(ERR_STATUS_DECIM_CFG_MASK, "DECIM_MODE 3");
        c.decim_mode = DM_PEAK; c.decim_factor = 2;  c.pattern = PAT_RAMP;
        arm_and_get_record(c, TE_FORCED, r, 40);
        expect_err(0, "peak, DECIM_FACTOR 2");

        // ---- ARM_BUSY: while armed (WAIT), record unaffected
        c = new_cfg(32, 32);  c.pattern = PAT_RAMP;
        configure(c);
        arm(c, TE_FORCED, x);
        wait_state(ACQ_WAIT, "busy");
        e.ctrl_pulse(CTRL_ARM_MASK);
        irq_pin(1, "ARM while armed");
        expect_err(ERR_STATUS_ARM_BUSY_MASK, "ARM while armed");
        force_trig();
        get_record(x, r);
        // during the readout
        configure(c);
        arm(c, TE_FORCED, x);
        e.sink.hold = 1;
        e.wait_adc(80);
        force_trig();
        wait (e.axis_vif.tvalid === 1'b1);
        e.ctrl_pulse(CTRL_ARM_MASK);
        expect_err(ERR_STATUS_ARM_BUSY_MASK, "ARM during the readout");
        e.sink.hold = 0;
        get_record(x, r);
        wait_idle("after readout");
        // while an ARM is pending (relay settling)
        e.wr(A_SETTLE_CYCLES, 3000);
        e.wr(A_AFE, e.sh(A_AFE));
        e.ctrl_pulse(CTRL_ARM_MASK);
        read_status(s);
        check(s[STATUS_ARM_PENDING_LSB] && s[STATUS_AFE_SETTLING_LSB], $sformatf("ARM pending while settling, STATUS %h", s));
        e.ctrl_pulse(CTRL_ARM_MASK);
        expect_err(ERR_STATUS_ARM_BUSY_MASK, "ARM while pending");
        abort();
        wait_idle("abort pending ARM");
        expect_no_packet(5, "aborted pending ARM");
        // pending ARM whose config turns invalid before the settle ends: rejected
        e.wr(A_AFE, e.sh(A_AFE));
        e.ctrl_pulse(CTRL_ARM_MASK);
        e.wr(A_POST_LEN, 0);
        wait_idle("pending ARM with invalid config", 10000);
        expect_err(ERR_STATUS_CFG_MASK, "pending ARM, POST_LEN set to 0 while settling");
        expect_no_packet(5, "pending ARM rejected");
        e.wr(A_POST_LEN, 32);
        e.wr(A_SETTLE_CYCLES, 20);
        e.wr(A_AFE, e.sh(A_AFE));
        e.wait_aclk(40);

        // ---- AFE_WRITE
        e.wr(A_AFE, 32'h3);
        e.wait_aclk(40);
        expect_err(0, "AFE write while idle");
        c = new_cfg(32, 32);  c.pattern = PAT_RAMP;
        configure(c);
        arm(c, TE_FORCED, x);                 // x.afe = 3 (latched at ARM)
        wait_state(ACQ_WAIT, "afe");
        e.wr(A_AFE, 32'h2C);
        irq_pin(1, "AFE write during the acquisition");
        expect_err(ERR_STATUS_AFE_WRITE_MASK, "AFE write during the acquisition");
        check(e.pins.gain_ctl == 2'b00 && e.pins.k1k0 == 2'b11 && e.pins.k_50ohm == 1'b0 && e.pins.k_acCplBar == 1'b1,
              "AFE pins follow the register at once");
        force_trig();
        get_record(x, r);
        e.wr(A_AFE, 0);
        e.wait_aclk(40);

        // ---- LOWZ_CLAMP
        e.wr(A_LOWZ_CLAMP_OR_COUNT, 8);
        e.wr(A_CTRL, CTRL_OHSHIT_LOWZ_CLAMP_MASK);
        e.wait_aclk(100);
        e.adc.set_dc(1.5);
        e.wait_adc(40);
        e.adc.set_sine(0.6, 193.0e3, 0.0);
        e.wait_aclk(20);
        irq_pin(1, "low-Z clamp");
        expect_err(ERR_STATUS_LOWZ_CLAMP_MASK, "low-Z clamp");
        e.wr(A_CTRL, 0);
        e.wait_aclk(40);

        // ---- several bits at once; W1C of one keeps the others and IRQ_STATUS.ERR
        c = new_cfg(16, 0);  configure(c);
        e.ctrl_pulse(CTRL_ARM_MASK);
        c = new_cfg(16, 16); c.decim_mode = DM_PEAK; c.decim_factor = 0; configure(c);
        e.ctrl_pulse(CTRL_ARM_MASK);
        e.rd(A_ERR_STATUS, v);
        check(v == (ERR_STATUS_CFG_MASK | ERR_STATUS_DECIM_CFG_MASK), $sformatf("two errors: ERR_STATUS %h", v));
        e.wr(A_IRQ_STATUS, IRQ_STATUS_ERR_MASK);    // read-only: no effect
        e.wr(A_ERR_STATUS, ERR_STATUS_CFG_MASK);
        e.rd(A_ERR_STATUS, v);
        check(v == ERR_STATUS_DECIM_CFG_MASK, $sformatf("after clearing CFG: ERR_STATUS %h", v));
        e.rd(A_IRQ_STATUS, v);
        check(v[IRQ_STATUS_ERR_LSB], "IRQ_STATUS.ERR with DECIM_CFG still set");
        irq_pin(1, "one error left");
        e.wr(A_ERR_STATUS, ERR_STATUS_DECIM_CFG_MASK);
        irq_pin(0, "all cleared");
        // ERR interrupt disabled: status still set, pin low
        e.wr(A_IRQ_ENABLE, 0);
        c = new_cfg(16, 0);  configure(c);
        e.ctrl_pulse(CTRL_ARM_MASK);
        irq_pin(0, "ERR not enabled");
        expect_err(ERR_STATUS_CFG_MASK, "ERR not enabled");
    endtask
endclass
