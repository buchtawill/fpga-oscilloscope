// test_regs_smoke: register map smoke test, all derived from the RDL (tb register
// package, reg_info()): reset values, ID / PARAMS, read/write storage (random patterns,
// read back), read-only registers ignore writes, singlepulse fields read 0, unmapped
// addresses read 0. WT_DATA (external, auto-incrementing) is skipped here (test_wt_access).
// Runs before env.init() so the reset values are seen untouched.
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
        logic [7:0]  unmapped[5];
        wait (e.pins.aresetn === 1'b1);
        e.wait_clk(10);
        for (int i = 0; i < NUM_REGS; i++) begin
            ri = reg_info(i);
            if (ri.addr == A_WT_DATA) continue;
            e.rd(ri.addr, v);
            check((v & ri.reset_mask) == (ri.reset & ri.reset_mask),
                  $sformatf("%s reset value %h, expected %h (mask %h)", ri.name, v, ri.reset, ri.reset_mask));
        end
        e.rd(A_ID, v);     check(v == 32'hDAC2_6301, $sformatf("ID %h", v));
        e.rd(A_PARAMS, v); check(v == e.wt_depth_log2, $sformatf("PARAMS %h", v));
        check(e.pins.irq === 1'b0 && e.pins.sync === 1'b0, "irq / sync after reset");

        info("read/write");
        for (int i = 0; i < NUM_REGS; i++) begin
            ri = reg_info(i);
            if (ri.rw_mask == 0 || ri.addr == A_WT_DATA) continue;
            repeat (3) begin
                pat = $urandom();
                // keep the SPI fast and the pacer off so random values cannot stall the test
                if (ri.addr == A_SPI_CFG) pat = pat & 32'h0303;
                if (ri.addr == A_CTRL) pat = pat & ~CTRL_ENABLE_MASK;
                e.wr(ri.addr, pat & ri.rw_mask);
                e.rd(ri.addr, v);
                check((v & ri.rw_mask) == (pat & ri.rw_mask),
                      $sformatf("%s: wrote %h read %h (rw mask %h)", ri.name, pat & ri.rw_mask, v, ri.rw_mask));
                check((v & ri.pulse_mask) == 0, $sformatf("%s: singlepulse bits read back %h", ri.name, v));
            end
            e.wr(ri.addr, ri.reset);
            e.rd(ri.addr, v);
            check((v & ri.rw_mask) == (ri.reset & ri.rw_mask), $sformatf("%s: restore, read %h", ri.name, v));
        end
        e.wait_quiet();

        info("read-only");
        for (int i = 0; i < NUM_REGS; i++) begin
            ri = reg_info(i);
            if (ri.ro_mask != 32'hFFFF_FFFF) continue;
            e.rd(ri.addr, v0);
            e.wr(ri.addr, ~v0);
            e.rd(ri.addr, v);
            check(v == v0, $sformatf("%s (read-only): %h -> %h after writing %h", ri.name, v0, v, ~v0));
        end
        unmapped = '{8'h50, 8'h54, 8'h80, 8'hC0, 8'hFC};
        foreach (unmapped[k]) begin
            e.rd(unmapped[k], v);
            check(v == 0, $sformatf("unmapped 0x%02h reads %h", unmapped[k], v));
        end
    endtask
endclass
