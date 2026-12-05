// tb_top.sv: shared testbench of dac_awg. One compile, the test is picked at run time:
// +TEST=<name> (a class in verif/tests/<name>.sv, factory in the generated test_list.svh),
// +SEED=<n> (printed; make passes the same value to -sv_seed).
//   clock    aclk 87.504375 MHz (MIG ui_clk)
//   DUT      dac_awg #(WT_DEPTH_LOG2 = 12) (the real size)
//   DAC      tb_pkg::ltc2630_model on the SPI pins (datasheet timing checks)
//   checks   tests + ref model in tb_pkg, SVA bound in tb_sva.sv, watchdog
//   result   last line "PASS <test> ..." or "FAIL <test> ... errors=<n>"
`timescale 1ns / 1ps
module tb_top;
    import tb_pkg::*;

    localparam int WT_DEPTH_LOG2 = 12;

    logic aclk = 1'b0;
    always #(ACLK_NS / 2.0) aclk = ~aclk;

    axil_if axil (aclk);
    axis_if axis (aclk);
    pins_if pins (aclk);

    initial begin
        pins.aresetn = 1'b0;
        repeat (16) @(posedge aclk);
        pins.aresetn <= 1'b1;
    end

    dac_awg #(.WT_DEPTH_LOG2(WT_DEPTH_LOG2)) dut (
        .aclk           (aclk),
        .aresetn        (pins.aresetn),
        .s_axil_awaddr  (axil.awaddr),
        .s_axil_awprot  (3'b000),
        .s_axil_awvalid (axil.awvalid),
        .s_axil_awready (axil.awready),
        .s_axil_wdata   (axil.wdata),
        .s_axil_wstrb   (axil.wstrb),
        .s_axil_wvalid  (axil.wvalid),
        .s_axil_wready  (axil.wready),
        .s_axil_bresp   (axil.bresp),
        .s_axil_bvalid  (axil.bvalid),
        .s_axil_bready  (axil.bready),
        .s_axil_araddr  (axil.araddr),
        .s_axil_arprot  (3'b000),
        .s_axil_arvalid (axil.arvalid),
        .s_axil_arready (axil.arready),
        .s_axil_rdata   (axil.rdata),
        .s_axil_rresp   (axil.rresp),
        .s_axil_rvalid  (axil.rvalid),
        .s_axil_rready  (axil.rready),
        .s_axis_tdata   (axis.tdata),
        .s_axis_tvalid  (axis.tvalid),
        .s_axis_tready  (axis.tready),
        .irq            (pins.irq),
        .sync           (pins.sync),
        .dac_cs_n       (pins.dac_cs_n),
        .dac_sck        (pins.dac_sck),
        .dac_sdi        (pins.dac_sdi)
    );

    env       e;
    test_base t;
    string    tname;
    int       seed, tmo_us;

    initial begin
        if (!$value$plusargs("TEST=%s", tname)) tname = "test_regs_smoke";
        if (!$value$plusargs("SEED=%d", seed))  seed  = 1;
        $display("TB: TEST=%s SEED=%0d WT_DEPTH_LOG2=%0d", tname, seed, WT_DEPTH_LOG2);
        e = new(axil, axis, pins, WT_DEPTH_LOG2);
        t = create_test(tname, e);
        if (t == null) begin
            $display("FAIL %s: unknown test", tname);
            $finish;
        end
        tmo_us = t.timeout_us;
        if ($value$plusargs("TIMEOUT_US=%d", tmo_us)) $display("TB: watchdog %0d us (+TIMEOUT_US)", tmo_us);
        e.start();
        fork : f_run
            begin
                if (!t.skip_init) e.init();
                t.run();
            end
            begin
                #(real'(tmo_us) * 1000.0);
                tb_error($sformatf("watchdog: test did not finish within %0d us", tmo_us));
            end
        join_any
        disable f_run;
        #1000;
        e.report();
        if (g_errors == 0)
            $display("PASS %s seed=%0d checks=%0d sim_time_us=%0.1f", tname, seed, g_checks, $realtime / 1000.0);
        else
            $display("FAIL %s seed=%0d errors=%0d sim_time_us=%0.1f", tname, seed, g_errors, $realtime / 1000.0);
        $finish;
    end
endmodule
