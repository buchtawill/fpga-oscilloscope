// tb_top.sv: shared testbench of ad9215_capture. One compile, the test is picked at
// run time: +TEST=<name> (a class in verif/tests/<name>.sv, factory in the generated
// test_list.svh), +SEED=<n> (printed; make passes the same value to -sv_seed).
//   clocks   aclk 87.5 MHz; adc_clk 50 MHz, random start / phase vs aclk
//   DUT      ad9215_capture #(DEPTH_LOG2) (make DEPTH=..., default 12 for speed)
//   ADC      ad9215_bfm on the DUT's forwarded clock / PDWN / D / OR pins
//   checks   tb_pkg classes (scoreboard / ref model), SVA bound in tb_sva.sv,
//            watchdog (test timeout_us, +TIMEOUT_US=<n> overrides)
//   result   last line "PASS <test> ..." or "FAIL <test> ... errors=<n>"
`timescale 1ns / 1ps
module tb_top;
    import tb_pkg::*;

    parameter int DEPTH_LOG2 = 12;

    // ------------------------------------------------------------ clocks / reset
    logic aclk = 1'b0, adc_clk = 1'b0;
    real  adc_phase_ns;
    always #5.714 aclk = ~aclk;
    initial begin
        adc_phase_ns = real'($urandom_range(19999)) / 1000.0;
        #(adc_phase_ns);
        forever #10.0 adc_clk = ~adc_clk;
    end

    axil_if axil (aclk);
    axis_if axis (aclk);
    pins_if pins (aclk, adc_clk);

    initial begin
        pins.aresetn = 1'b0;
        repeat (16) @(posedge aclk);
        pins.aresetn <= 1'b1;
    end

    // ------------------------------------------------------------ DUT
    ad9215_capture #(.DEPTH_LOG2(DEPTH_LOG2)) dut (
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
        .m_axis_tdata   (axis.tdata),
        .m_axis_tvalid  (axis.tvalid),
        .m_axis_tready  (axis.tready),
        .m_axis_tlast   (axis.tlast),
        .irq            (pins.irq),
        .adc_clk        (adc_clk),
        .adc_d          (pins.adc_d),
        .adc_or         (pins.adc_or),
        .adc_clk_out    (pins.adc_clk_out),
        .adc_pdwn       (pins.adc_pdwn),
        .trig_in        (pins.trig_in),
        .gain_ctl       (pins.gain_ctl),
        .k1k0           (pins.k1k0),
        .k_50ohm        (pins.k_50ohm),
        .k_acCplBar     (pins.k_acCplBar)
    );

    // ------------------------------------------------------------ ADC model
    real ain = 0.0;
    ad9215_bfm #(.WAKE_TIME_NS(2000.0), .SEED(1)) u_bfm (
        .clk  (pins.adc_clk_out),
        .pdwn (pins.adc_pdwn),
        .ain  (ain),
        .d    (pins.adc_d),
        .or_o (pins.adc_or)
    );

    class bfm_api extends adc_api;
        virtual task set_dc(input real v);                              u_bfm.set_dc(v);               endtask
        virtual task set_sine(input real amp, input real freq, input real offs);     u_bfm.set_sine(amp, freq, offs);     endtask
        virtual task set_square(input real amp, input real freq, input real offs);   u_bfm.set_square(amp, freq, offs);   endtask
        virtual task set_triangle(input real amp, input real freq, input real offs); u_bfm.set_triangle(amp, freq, offs); endtask
        virtual task set_noise(input real lsb_rms);                     u_bfm.set_errors(0.0, 0.0, lsb_rms); endtask
        virtual task set_seed(input int s);                             u_bfm.set_seed(s);             endtask
        virtual task use_queue();                                       u_bfm.use_queue();             endtask
        virtual task push_analog(input real v);                         u_bfm.push_analog(v);          endtask
        virtual function int queue_size();                              return u_bfm.aq.size();        endfunction
    endclass

    // ------------------------------------------------------------ test launcher
    env       e;
    test_base t;
    bfm_api   api;
    string    tname;
    int       seed, tmo_us;

    initial begin
        if (!$value$plusargs("TEST=%s", tname)) tname = "test_regs_smoke";
        if (!$value$plusargs("SEED=%d", seed))  seed  = 1;
        $display("TB: TEST=%s SEED=%0d DEPTH_LOG2=%0d adc_clk phase %0.3f ns", tname, seed, DEPTH_LOG2, adc_phase_ns);
        api = new();
        e   = new(axil, axis, pins, DEPTH_LOG2, api);
        api.set_seed(seed);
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
            $display("PASS %s seed=%0d depth_log2=%0d checks=%0d sim_time_us=%0.1f", tname, seed, DEPTH_LOG2, g_checks, $realtime / 1000.0);
        else
            $display("FAIL %s seed=%0d depth_log2=%0d errors=%0d sim_time_us=%0.1f", tname, seed, DEPTH_LOG2, g_errors, $realtime / 1000.0);
        $finish;
    end
endmodule
