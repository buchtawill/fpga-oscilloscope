// test_irq: IRQ_STATUS / IRQ_ENABLE / irq pin.
//   - each source alone (REC_DONE, TRIG, OVR, ERR), enabled and disabled: the status
//     bit is set either way, the pin is high only if enabled; W1C clears status and pin
//   - TRIG is set at the trigger (readout stalled: TRIG without REC_DONE yet);
//     REC_DONE after TLAST; OVR only for records with OR samples (with REC_DONE)
//   - W1C of one bit leaves the others; writing 0 changes nothing; IRQ_STATUS.ERR
//     follows ERR_STATUS and is not cleared by a write to IRQ_STATUS
//   - no interrupt for an aborted acquisition / readout (REC_DONE, OVR)
//   - all enables: pin = OR of the enabled sources
class test_irq extends test_base;
    function new(env e);
        super.new(e);
        name = "test_irq";
        timeout_us = 20000;
    endfunction

    task pin(input bit exp, input string what);
        e.wait_aclk(4);
        check(e.pins.irq === exp, $sformatf("%s: irq pin %b, expected %b", what, e.pins.irq, exp));
    endtask

    task status(input logic [31:0] exp, input string what);
        logic [31:0] v;
        e.rd(A_IRQ_STATUS, v);
        check(v == exp, $sformatf("%s: IRQ_STATUS %h, expected %h", what, v, exp));
    endtask

    // one record (ovr: saturating test source), readout held until TRIG is checked
    task record_irq(input bit ovr, input logic [31:0] en);
        acq_cfg c;
        rec_exp x;
        record  r;
        logic [31:0] exp;
        info($sformatf("record, ovr %0d, IRQ_ENABLE %h", ovr, en));
        e.wr(A_IRQ_ENABLE, en);
        c = new_cfg(16, 32);
        c.pattern = ovr ? PAT_SQUARE : PAT_RAMP;
        c.amp = 800;
        configure(c);
        status(0, "before the record");
        pin(0, "before the record");
        e.sink.hold = 1;
        arm(c, TE_FORCED, x);
        e.wait_adc(40);
        status(0, "armed, no trigger yet");
        force_trig();
        wait (e.axis_vif.tvalid === 1'b1);
        e.wait_aclk(10);
        status(IRQ_STATUS_TRIG_MASK, "after the trigger, readout stalled");
        pin(en[IRQ_ENABLE_TRIG_LSB], "TRIG");
        e.sink.hold = 0;
        get_record(x, r);
        e.wait_aclk(10);
        exp = IRQ_STATUS_TRIG_MASK | IRQ_STATUS_REC_DONE_MASK | (ovr ? IRQ_STATUS_OVR_MASK : 0);
        status(exp, "after TLAST");
        pin((exp & en) != 0, "after TLAST");
        // W1C one by one
        e.wr(A_IRQ_STATUS, 0);
        status(exp, "write 0");
        e.wr(A_IRQ_STATUS, IRQ_STATUS_TRIG_MASK);
        exp &= ~IRQ_STATUS_TRIG_MASK;
        status(exp, "TRIG cleared");
        pin((exp & en) != 0, "TRIG cleared");
        e.wr(A_IRQ_STATUS, IRQ_STATUS_REC_DONE_MASK);
        exp &= ~IRQ_STATUS_REC_DONE_MASK;
        status(exp, "REC_DONE cleared");
        pin((exp & en) != 0, "REC_DONE cleared");
        e.wr(A_IRQ_STATUS, IRQ_STATUS_OVR_MASK);
        status(0, "all cleared");
        pin(0, "all cleared");
        wait_idle("after record");
    endtask

    virtual task run();
        acq_cfg c;
        rec_exp x;
        record  r;
        logic [31:0] v;
        e.adc.set_sine(0.6, 193.0e3, 0.0);
        e.sink.set_backpressure(80, 1, 6);
        status(0, "reset");
        record_irq(0, 0);
        record_irq(1, 0);
        record_irq(0, IRQ_ENABLE_REC_DONE_MASK);
        record_irq(0, IRQ_ENABLE_TRIG_MASK);
        record_irq(1, IRQ_ENABLE_OVR_MASK);
        record_irq(0, IRQ_ENABLE_OVR_MASK);         // no OR: pin stays low
        record_irq(1, IRQ_ENABLE_ERR_MASK);         // no error: pin stays low
        record_irq(1, 32'hF);

        // ERR: status follows ERR_STATUS, pin only when enabled, IRQ_STATUS write does not clear
        for (int en = 0; en <= 1; en++) begin
            e.wr(A_IRQ_ENABLE, en ? IRQ_ENABLE_ERR_MASK : 0);
            e.wr(A_POST_LEN, 0);
            e.ctrl_pulse(CTRL_ARM_MASK);
            status(IRQ_STATUS_ERR_MASK, "ERR");
            pin(en, "ERR");
            e.wr(A_IRQ_STATUS, 32'hF);
            status(IRQ_STATUS_ERR_MASK, "ERR after IRQ_STATUS write");
            e.wr(A_ERR_STATUS, ERR_STATUS_CFG_MASK);
            status(0, "ERR_STATUS cleared");
            pin(0, "ERR_STATUS cleared");
        end

        // aborted readout of a saturating record: TRIG only (no REC_DONE, no OVR)
        e.wr(A_IRQ_ENABLE, 32'hF);
        c = new_cfg(100, 400);
        c.pattern = PAT_SQUARE; c.amp = 800;
        configure(c);
        arm(c, TE_FORCED, x);
        x.abort_mode = AB_YES;
        x.counts = 0;
        e.wait_adc(150);
        force_trig();
        wait_words(HDR_W + 50);
        abort();
        get_record(x, r);
        wait_idle("aborted");
        status(IRQ_STATUS_TRIG_MASK, "aborted readout");
        clear_irqs();
        pin(0, "after abort");
        // aborted before the trigger: nothing
        configure(c);
        arm(c, TE_FORCED, x);
        e.wait_adc(50);
        abort();
        wait_idle("aborted in FILL");
        expect_no_packet(20, "aborted in FILL");
        status(0, "aborted in FILL");
        pin(0, "aborted in FILL");
        e.wr(A_IRQ_ENABLE, 0);
    endtask
endclass
