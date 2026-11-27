// test_regs_smoke: register map smoke test, all derived from the RDL (tb register
// package, reg_info()): reset values, ID / PARAMS, read/write storage (random
// patterns, read back), read-only registers ignore writes, singlepulse fields read
// 0, W1C fields (ERR_STATUS.CFG set by a rejected ARM: a 0 write keeps it, a 1
// write clears it), unmapped addresses read 0. Runs before env.init() so the reset
// values are seen untouched; ends with one forced record as a sanity check.
class test_regs_smoke extends test_base;
    function new(env e);
        super.new(e);
        name = "test_regs_smoke";
        timeout_us = 5000;
        skip_init = 1;
    endfunction

    virtual task run();
        reg_info_t   ri;
        logic [31:0] v, v0, pat;
        record       r;
        acq_cfg      c;
        logic [7:0]  unmapped[5];
        wait (e.pins.aresetn === 1'b1);
        e.wait_aclk(10);
        info("reset values");

        // ---- reset values (fields with an RDL reset value) and constants
        for (int i = 0; i < NUM_REGS; i++) begin
            ri = reg_info(i);
            e.rd(ri.addr, v);
            check((v & ri.reset_mask) == (ri.reset & ri.reset_mask),
                  $sformatf("%s reset value %h, expected %h (mask %h)", ri.name, v, ri.reset, ri.reset_mask));
        end
        e.rd(A_ID, v);     check(v == 32'hAD92_1501, $sformatf("ID %h", v));
        e.rd(A_PARAMS, v); check(v == e.depth_log2, $sformatf("PARAMS %h, DEPTH_LOG2 %0d", v, e.depth_log2));
        e.rd(A_STATUS, v);
        check(fget(v, STATUS_ACQ_STATE_LSB, STATUS_ACQ_STATE_MASK) == ACQ_IDLE && !v[STATUS_BUSY_LSB] &&
              !v[STATUS_ARM_PENDING_LSB], $sformatf("STATUS after reset %h", v));
        check(e.pins.adc_pdwn === 1'b0 && e.pins.k_50ohm === 1'b0 && e.pins.gain_ctl === 2'b00 &&
              e.pins.k1k0 === 2'b00 && e.pins.k_acCplBar === 1'b0 && e.pins.irq === 1'b0,
              "output pins after reset");

        info("read/write");
        // ---- plain read/write storage: random patterns, read back, then restore
        for (int i = 0; i < NUM_REGS; i++) begin
            ri = reg_info(i);
            if (ri.rw_mask == 0) continue;
            repeat (3) begin
                pat = $urandom();
                e.wr(ri.addr, pat & ri.rw_mask);
                e.rd(ri.addr, v);
                check((v & ri.rw_mask) == (pat & ri.rw_mask),
                      $sformatf("%s: wrote %h read %h (rw mask %h)", ri.name, pat & ri.rw_mask, v, ri.rw_mask));
                check((v & ri.pulse_mask) == 0, $sformatf("%s: singlepulse bits read back %h", ri.name, v));
            end
            e.wr(ri.addr, ri.reset);
            e.rd(ri.addr, v);
            check((v & ri.rw_mask) == (ri.reset & ri.rw_mask), $sformatf("%s: restore to reset value, read %h", ri.name, v));
        end

        // the random AFE writes restarted the settle timer with a random SETTLE_CYCLES:
        // restart it with a short one
        e.wr(A_SETTLE_CYCLES, 50);
        e.wr(A_AFE, AFE_RESET);
        info("read-only");
        // ---- read-only registers: a write changes nothing (STATUS / IRQ_STATUS are live)
        for (int i = 0; i < NUM_REGS; i++) begin
            ri = reg_info(i);
            if (ri.ro_mask != 32'hFFFF_FFFF && ri.addr != A_PARAMS) continue;
            e.rd(ri.addr, v0);
            e.wr(ri.addr, ~v0);
            e.rd(ri.addr, v);
            check(v == v0, $sformatf("%s (read-only): %h -> %h after writing %h", ri.name, v0, v, ~v0));
        end
        // unmapped addresses read 0
        unmapped = '{8'h4C, 8'h6C, 8'h7C, 8'h90, 8'hFC};
        foreach (unmapped[k]) begin
            e.rd(unmapped[k], v);
            check(v == 0, $sformatf("unmapped 0x%02h reads %h", unmapped[k], v));
        end

        info("W1C");
        // ---- W1C: ERR_STATUS.CFG via an ARM with POST_LEN = 0
        e.wr(A_POST_LEN, 0);
        e.ctrl_pulse(CTRL_ARM_MASK);
        e.rd(A_ERR_STATUS, v);
        check(v == ERR_STATUS_CFG_MASK, $sformatf("ERR_STATUS %h after ARM with POST_LEN 0", v));
        e.rd(A_CTRL, v);
        check(v == 0, $sformatf("CTRL reads %h (singlepulse ARM must read 0)", v));
        e.wr(A_ERR_STATUS, 0);
        e.rd(A_ERR_STATUS, v);
        check(v == ERR_STATUS_CFG_MASK, $sformatf("ERR_STATUS %h after writing 0 (W1C keeps it)", v));
        e.wr(A_ERR_STATUS, ERR_STATUS_CFG_MASK);
        e.rd(A_ERR_STATUS, v);
        check(v == 0, $sformatf("ERR_STATUS %h after W1C", v));
        e.wr(A_POST_LEN, POST_LEN_RESET);

        info("sanity record");
        // ---- sanity: bring the ADC up, one forced record
        e.init();
        c = new_cfg(32, 32);
        c.pattern = PAT_RAMP;
        arm_and_get_record(c, TE_FORCED, r, 100);
        check(r != null && r.complete(), "sanity record");
    endtask
endclass
