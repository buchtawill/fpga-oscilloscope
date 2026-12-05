// test_dds: SOURCE 1. Random wavetable (and a sine table) loaded through WT_DATA; runs
// with random RATE_INC (up to the SPI frame rate), PHASE_INC (small, near 2^31, odd,
// off-grid), PHASE_OFFSET, gain, offset. Every frame's code is checked against the
// reference (table shadow + formula), the tick timing exactly against the NCO model
// (ceil(k 2^32 / rate) cycles after the first sample), and sync per frame. Also: phase
// increment 0 = DC from one entry, and a RESTART mid-run restarts from PHASE_OFFSET.
class test_dds extends test_base;
    function new(env e);
        super.new(e);
        name = "test_dds";
        timeout_us = 60000;
    endfunction

    virtual task run();
        logic [31:0] rmax, rate, inc, ph0;
        int fc = frame_cycles();
        rmax = max_rate(fc);
        info("random table");
        load_random_wt(0);
        dds_run(rmax, 32'h0100_0000, 0, 8192, 2048, 64);                   // max rate, 256 samples / period
        dds_run(rmax / 3, 32'h8000_0000, 32'h4000_0000, 8192, 2048, 20);   // Nyquist
        dds_run(rmax, 32'h0000_0000, 32'h1234_5678, 8192, 2048, 8);         // inc 0: DC
        repeat (12) begin
            rate = $urandom_range(rmax, rmax / 64);
            case ($urandom_range(3))
                0: inc = $urandom_range(32'h0100_0000);
                1: inc = 32'h8000_0000 + $urandom_range(32'h0100_0000) - 32'h0080_0000;
                2: inc = $urandom() | 1;
                default: inc = $urandom_range(4096) << 20;
            endcase
            ph0 = $urandom();
            dds_run(rate, inc, ph0, sx18($urandom_range(16384) - 8192), $urandom_range(4095), 48);
        end
        info("sine table");
        load_random_wt(2);
        dds_run(rmax, 32'h0040_0000, 0, 8192, 2048, 100);
        dds_run(rmax / 7, 32'h0123_4567, 32'hC000_0000, -6000, 2703, 100);

        info("restart mid-run");
        begin
            bit clip;
            e.wr(A_PHASE_INC, 32'h0200_0000);
            e.wr(A_PHASE_OFFSET, 32'h3000_0000);
            e.wr(A_RATE_INC, rmax / 2);
            e.wait_quiet();
            enable(SRC_DDS);
            e.wait_frames(10);
            e.clear_logs();
            e.wr(A_CTRL, fld(1, CTRL_ENABLE_LSB, CTRL_ENABLE_MASK) | fld(SRC_DDS, CTRL_SOURCE_LSB, CTRL_SOURCE_MASK) |
                         CTRL_RESTART_MASK);
            e.wait_frames(12);
            disable_gen(SRC_DDS);
            e.wait_quiet();
            // the frames logged after clear: maybe one or two old-phase frames, then sample 0 again
            begin
                int k0 = -1;
                int c0 = ref_code(sx16(e.wt_at(32'h3000_0000)), -6000, 2703, clip);
                for (int k = 0; k < 4 && k0 < 0; k++)
                    if (e.dac.frames[k].code == c0) k0 = k;
                check(k0 >= 0, "RESTART: sample 0 (PHASE_OFFSET) not seen");
                if (k0 >= 0)
                    for (int k = 0; k < 8; k++)
                        check_upd(k0 + k, ref_code(sx16(e.wt_at(e.phase_k(32'h3000_0000, 32'h0200_0000, k))), -6000, 2703, clip),
                                  "after RESTART");
            end
        end
    endtask
endclass
