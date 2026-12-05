// test_spi_timing: SPI_CFG. For random HALF_PERIOD / CS_GAP (0 acts as 1) the LTC2630
// model checks every datasheet minimum (t1..t10, 50 MHz); here: the SCK period is exactly
// 2 * HALF_PERIOD aclk cycles, high / low exactly HALF_PERIOD, and back-to-back frames
// (pacer faster than the frame rate) are exactly (2*24 + 1) * HALF_PERIOD + CS_GAP apart.
// Codes are checked against the DC formula.
class test_spi_timing extends test_base;
    function new(env e);
        super.new(e);
        name = "test_spi_timing";
        timeout_us = 30000;
    endfunction

    task one(input int half, input int gap);
        int fc = frame_cycles(half, gap);
        real hp = real'((half == 0) ? 1 : half) * ACLK_NS;
        bit clip;
        e.wr(A_SPI_CFG, fld(half, SPI_CFG_HALF_PERIOD_LSB, SPI_CFG_HALF_PERIOD_MASK) |
                        fld(gap, SPI_CFG_CS_GAP_LSB, SPI_CFG_CS_GAP_MASK));
        e.wr(A_RATE_INC, 32'hFFFF_FFFF);
        e.wr(A_DC_VALUE, 16'h1234);
        e.wait_quiet(fc + 50);
        e.clear_logs();
        enable(SRC_DC);
        e.wait_frames(6);
        disable_gen();
        e.wait_quiet(fc + 50);
        for (int k = 0; k < 6; k++) begin
            ltc2630_model::frame_t f = e.dac.frames[k];
            check_upd(k, ref_code(16'sh1234, 8192, 2048, clip), "spi timing");
            check(f.nbits == 24, $sformatf("%0d bits", f.nbits));
            check(f.min_sck_period > 2.0 * hp - 0.01 && f.min_sck_period < 2.0 * hp + 0.01 &&
                  f.min_high > hp - 0.01 && f.min_high < hp + 0.01 && f.min_low > hp - 0.01 && f.min_low < hp + 0.01,
                  $sformatf("half %0d: SCK period %0.3f high %0.3f low %0.3f ns, expected %0.3f / %0.3f", half,
                            f.min_sck_period, f.min_high, f.min_low, 2.0 * hp, hp));
            if (k > 0)
                check(f.cyc - e.dac.frames[k - 1].cyc == fc,
                      $sformatf("half %0d gap %0d: frames %0d cycles apart, expected %0d", half, gap, f.cyc - e.dac.frames[k - 1].cyc, fc));
        end
    endtask

    virtual task run();
        set_scale(8192, 2048);
        one(1, 2);   // reset values
        one(1, 1);
        one(0, 0);   // act as 1 / 1
        one(2, 1);
        one(3, 7);
        one(255, 255);
        repeat (6) one($urandom_range(8, 1), $urandom_range(8, 1));
        e.wr(A_SPI_CFG, SPI_CFG_RESET);
    endtask
endclass
