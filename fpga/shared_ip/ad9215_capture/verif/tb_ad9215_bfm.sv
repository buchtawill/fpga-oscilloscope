// tb_ad9215_bfm.sv: self-checking testbench for the AD9215 behavioral model.
// Checks: high-Z in standby, X during wake + pipeline refill, offset-binary and
// two's-complement coding at DC points (both clamps, OR, LSB boundaries, 1 V
// span), 5-cycle latency, aperture delay, tOD X window / fixed / random hold,
// gain/offset/noise errors and seed determinism, analog queue, built-in
// generators vs. scoreboard, pdwn mid-run cancelling pending words, and the
// clock-rate warnings. A monitor samples the pins 7 ns after every CLK rise
// and checks each valid word against bfm.get_expected().
`timescale 1ns / 1ps
module tb_ad9215_bfm;
    localparam real WAKE = 2000.0;
    localparam real LSB  = 2.0 / 1024.0;

    real  half = 10.0;               // 50 MSPS
    logic clk  = 0;
    always #(half) clk = ~clk;

    logic       pdwn = 1;            // board pull-up: standby until driven low
    real        ain  = 0.0;
    wire  [9:0] d;
    wire        or_o;

    ad9215_bfm #(.WAKE_TIME_NS(WAKE), .SEED(3)) bfm (
        .clk(clk), .pdwn(pdwn), .ain(ain), .d(d), .or_o(or_o));

    int errors = 0;
    task automatic check(input bit cond, input string msg);
        if (!cond) begin
            errors++;
            if (errors <= 30) $error("%t: %s", $realtime, msg);
        end
    endtask

    // ----------------------------------------------------------- monitor
    typedef struct {
        realtime    t_sample;
        real        v;
        logic [9:0] d;
        logic       ovr;
    } seen_t;
    seen_t seen[$];
    bit    mon_en    = 1;
    int    mon_words = 0;

    task automatic mon_check();
        logic [9:0] ed; logic eo; real v; realtime ts, tv; seen_t s;
        if ((^{or_o, d}) === 1'bx) return;          // X or Z: not a word
        if (!bfm.get_expected(ed, eo, v, ts, tv)) begin
            check(0, $sformatf("valid word %h on pins but scoreboard empty", d));
            return;
        end
        check(ed === d && eo === or_o,
              $sformatf("pins %h/%b != expected %h/%b", d, or_o, ed, eo));
        check(($realtime - tv) > 0.49 && ($realtime - tv) < 4.51,
              $sformatf("t_valid %t not in tOD window before monitor", tv));
        s.t_sample = ts; s.v = v; s.d = d; s.ovr = or_o;
        seen.push_back(s);
        mon_words++;
    endtask

    always @(posedge clk) if (mon_en) fork begin #7.0; mon_check(); end join_none

    // ----------------------------------------------------------- helpers
    task automatic edges(input int n); repeat (n) @(posedge clk); endtask

    task automatic dc_point(input real v, input logic [9:0] code, input logic ovr);
        logic [9:0] ic; logic io;
        bfm.set_dc(v);
        edges(7);
        #10.0;
        check(d === code && or_o === ovr,
              $sformatf("DC %f V: got %h/%b, want %h/%b", v, d, or_o, code, ovr));
        bfm.ideal_code(v, ic, io);
        check(ic === code && io === ovr, $sformatf("ideal_code(%f) = %h/%b", v, ic, io));
    endtask

    function automatic int code_of(input real v); return int'($floor(v / LSB + 0.5)) + 512; endfunction

    // collect the codes of `n` seen words sampled after time t0
    task automatic collect_after(input realtime t0, input int n, output int codes[$]);
        codes.delete();
        while (codes.size() < n) begin
            @(posedge clk);
            while (seen.size() > 0) begin
                seen_t s = seen.pop_front();
                if (s.t_sample > t0 && codes.size() < n) codes.push_back(s.d);
            end
        end
    endtask

    // ----------------------------------------------------------- tests
    initial begin
        realtime t0, t_fall, e;
        int codes_a[$], codes_b[$];
        int warn0;
        real sum, sq, mean, rms, vmin, vmax;
        bit  saw_hi, saw_lo, saw_a, saw_b;

        // ---- standby: high-Z
        #50;
        check(d === 10'bz && or_o === 1'bz, "outputs not high-Z in standby");

        // ---- wake: X until wake time + pipeline refill, then valid
        bfm.set_dc(0.0);
        @(posedge clk); #1.0;
        pdwn = 0;
        t_fall = $realtime;
        #0.1;
        check(d === 10'bx && or_o === 1'bx, "outputs not X right after pdwn fall");
        while ($realtime + 20.0 < t_fall + WAKE) begin
            @(posedge clk); #10.0;
            check(d === 10'bx, "outputs not X during wake");
        end
        // first edge whose sample (edge + 2.4 ns) is after wake-up
        do @(posedge clk); while ($realtime + 2.4 < t_fall + WAKE);
        for (int k = 1; k <= 5; k++) begin
            @(posedge clk); #10.0;
            if (k < 5) check(d === 10'bx, $sformatf("not X %0d cycles after first valid sample", k));
            else       check(d === 10'd512 && or_o === 1'b0, $sformatf("first valid word %h/%b", d, or_o));
        end
        $display("wake/high-Z checks done at %t", $realtime);

        // ---- offset binary coding, 2 V span
        dc_point( 0.0,              10'd512,  1'b0);
        dc_point( 0.5,              10'd768,  1'b0);
        dc_point(-LSB,              10'd511,  1'b0);
        dc_point( 0.49 * LSB,       10'd512,  1'b0);
        dc_point( 0.51 * LSB,       10'd513,  1'b0);
        dc_point(-1.0,              10'd0,    1'b0);
        dc_point(-1.0 - 0.49 * LSB, 10'd0,    1'b0);
        dc_point(-1.0 - LSB,        10'd0,    1'b1);
        dc_point(-1.5,              10'd0,    1'b1);
        dc_point( 1.0 - LSB,        10'd1023, 1'b0);
        dc_point( 1.0 - 0.51 * LSB, 10'd1023, 1'b0);
        dc_point( 1.0 - 0.49 * LSB, 10'd1023, 1'b1);
        dc_point( 1.0,              10'd1023, 1'b1);
        dc_point( 1.5,              10'd1023, 1'b1);
        // 1 V span
        bfm.set_span(1.0);
        dc_point( 0.25,             10'd768,  1'b0);
        dc_point(-0.5,              10'd0,    1'b0);
        dc_point( 0.5 - LSB / 2.0,  10'd1023, 1'b0);
        dc_point( 0.5,              10'd1023, 1'b1);
        dc_point(-0.5 - LSB / 2.0,  10'd0,    1'b1);
        bfm.set_span(2.0);
        // two's complement
        bfm.set_format(1);
        dc_point( 0.0,              10'h000,  1'b0);
        dc_point(-LSB,              10'h3FF,  1'b0);
        dc_point(-1.0,              10'h200,  1'b0);
        dc_point( 1.0 - LSB,        10'h1FF,  1'b0);
        dc_point( 1.5,              10'h1FF,  1'b1);
        dc_point(-1.5,              10'h200,  1'b1);
        bfm.set_format(0);
        $display("coding checks done at %t", $realtime);

        // ---- latency + tOD X window + aperture (external input)
        ain = -0.5;                                  // code 256
        bfm.use_ext();
        edges(8);
        @(posedge clk); #1.0 ain = 0.5;              // before tA: sample E sees 0.5 (768)
        for (int k = 1; k <= 5; k++) begin
            @(posedge clk);
            #2.4 check(d === 10'd256, $sformatf("XWIN k=%0d: word changed before tOD_min", k));
            #2.1 check(d === 10'bx && or_o === 1'bx, $sformatf("XWIN k=%0d: not X inside tOD window", k));
            #2.1 check(d === ((k < 5) ? 10'd256 : 10'd768),
                       $sformatf("latency k=%0d: got %h", k, d));
        end
        // aperture: change 3.0 ns after edge F (after tA): sample F still old (0.5)
        @(posedge clk); #3.0 ain = -0.5;
        edges(5); #6.6 check(d === 10'd768, "aperture: sample F saw a change made after tA");
        edges(1); #6.6 check(d === 10'd256, "aperture: sample F+1 missed the change");

        // ---- fixed tOD
        bfm.set_tod_mode(bfm.TOD_FIXED);
        edges(3);
        @(posedge clk); #1.0 ain = 0.5;
        edges(4);
        @(posedge clk);
        #3.0 check(d === 10'd256, "FIXED: X or change before tOD_typ");
        #1.7 check(d === 10'd256, "FIXED: changed before 4.8 ns");
        #0.2 check(d === 10'd768, "FIXED: not changed at 4.9 ns");
        $display("latency/tOD/aperture checks done at %t", $realtime);

        // ---- random tOD + sine beyond full scale (OR on both sides)
        bfm.set_tod_mode(bfm.TOD_RANDOM);
        bfm.set_sine(1.2, 1.37e6, 0.0, 30.0);
        edges(8);
        seen.delete();
        begin
            logic [9:0] prev; logic prev_or;
            @(posedge clk); #6.6; prev = d; prev_or = or_o;
            repeat (3000) begin
                @(posedge clk);
                #2.4 check(d === prev && or_o === prev_or, "RANDOM: word not held until tOD_min");
                #4.2 check((^{or_o, d}) !== 1'bx, "RANDOM: word not valid at tOD_max");
                prev = d; prev_or = or_o;
            end
        end
        edges(2);
        saw_hi = 0; saw_lo = 0;
        foreach (seen[i]) begin
            logic [9:0] ic; logic io;
            check(seen[i].v == bfm.analog_at(seen[i].t_sample),
                  $sformatf("sine: scoreboard v %f != analog_at %f", seen[i].v, bfm.analog_at(seen[i].t_sample)));
            bfm.ideal_code(seen[i].v, ic, io);
            check(ic === seen[i].d && io === seen[i].ovr, "sine: word != ideal_code(v)");
            if (seen[i].ovr) check(seen[i].d == 0 || seen[i].d == 1023, "OR set on a non-clamped code");
            if (seen[i].ovr && seen[i].d[9])  saw_hi = 1;
            if (seen[i].ovr && !seen[i].d[9]) saw_lo = 1;
        end
        check(saw_hi && saw_lo, "sine 1.2 V did not overrange on both sides");
        check(seen.size() > 2900, $sformatf("monitor saw only %0d words", seen.size()));
        bfm.set_tod_mode(bfm.TOD_XWIN);

        // ---- square / triangle
        bfm.set_square(0.5, 1.0e6);
        edges(8); seen.delete(); edges(200);
        saw_a = 0; saw_b = 0;
        foreach (seen[i]) begin
            check(seen[i].d == 256 || seen[i].d == 768, $sformatf("square: code %0d", seen[i].d));
            if (seen[i].d == 256) saw_a = 1;
            if (seen[i].d == 768) saw_b = 1;
        end
        check(saw_a && saw_b, "square: missing a level");
        bfm.set_triangle(1.0, 1.0e6, -0.1);
        edges(8); seen.delete(); edges(200);
        vmin = 9; vmax = -9;
        foreach (seen[i]) begin
            if (seen[i].v < vmin) vmin = seen[i].v;
            if (seen[i].v > vmax) vmax = seen[i].v;
            check(seen[i].v == bfm.analog_at(seen[i].t_sample), "triangle: v != analog_at");
        end
        check(vmin < -1.0 && vmin > -1.2 && vmax > 0.8 && vmax <= 0.9,
              $sformatf("triangle range %f..%f", vmin, vmax));
        bfm.set_ramp(1.0, 1.0e6);
        edges(8); seen.delete(); edges(100);
        foreach (seen[i]) check(seen[i].v == bfm.analog_at(seen[i].t_sample), "ramp: v != analog_at");
        $display("generator checks done at %t", $realtime);

        // ---- gain / offset errors
        bfm.set_errors(0.0, 3.0, 0.0);
        dc_point(0.0, 10'd515, 1'b0);
        bfm.set_errors(10.0, 0.0, 0.0);
        dc_point(0.5, 10'd794, 1'b0);      // 0.55 V -> 281.6 LSB -> 512 + 282
        bfm.set_errors(0.0, 0.0, 0.0);

        // ---- noise statistics
        bfm.set_dc(0.0);
        bfm.set_errors(0.0, 0.0, 2.0);
        @(posedge clk); t0 = $realtime;
        collect_after(t0, 4000, codes_a);
        sum = 0; sq = 0;
        foreach (codes_a[i]) begin sum += codes_a[i]; sq += real'(codes_a[i]) * codes_a[i]; end
        mean = sum / codes_a.size();
        rms  = $sqrt(sq / codes_a.size() - mean * mean);
        $display("noise 2.0 LSB rms: mean %f, rms %f", mean, rms);
        check(mean > 511.85 && mean < 512.15, $sformatf("noise mean %f", mean));
        check(rms > 1.85 && rms < 2.2, $sformatf("noise rms %f", rms));

        // ---- seed determinism
        @(posedge clk); bfm.set_seed(42); t0 = $realtime;
        collect_after(t0, 40, codes_a);
        @(posedge clk); bfm.set_seed(42); t0 = $realtime;
        collect_after(t0, 40, codes_b);
        check(codes_a == codes_b, "same seed gave a different noise sequence");
        bfm.set_errors(0.0, 0.0, 0.0);

        // ---- analog queue
        for (int i = 0; i < 100; i++) bfm.push_analog((i * 7 - 512) * LSB);
        @(posedge clk); bfm.use_queue(); t0 = $realtime - 0.001;
        collect_after(t0, 110, codes_a);
        foreach (codes_a[i])
            check(codes_a[i] == ((i < 100) ? i * 7 : 99 * 7),
                  $sformatf("queue word %0d = %0d", i, codes_a[i]));
        $display("error/noise/queue checks done at %t", $realtime);

        // ---- pdwn mid-run: Z at once, pending word cancelled, wake again
        bfm.set_sine(0.9, 2.1e6);
        edges(10);
        @(posedge clk); #3.0 pdwn = 1;
        #0.1 check(d === 10'bz && or_o === 1'bz, "not high-Z right after pdwn rise");
        #3.5 check(d === 10'bz && or_o === 1'bz, "pending word overwrote high-Z");
        repeat (8) begin @(posedge clk); #7.0 check(d === 10'bz && or_o === 1'bz, "not high-Z in standby"); end
        check(bfm.sb_count() == 0, $sformatf("%0d stale scoreboard records", bfm.sb_count()));
        // wake with garbage outputs this time; monitor off while garbage is on the pins
        mon_en = 0;
        bfm.wake_garbage = 1;
        @(posedge clk); #1.0 pdwn = 0; t_fall = $realtime;
        saw_a = 0;
        repeat (20) begin @(posedge clk); #10.0; if ((^d) !== 1'bx) saw_a = 1; end
        check(saw_a, "wake_garbage: no non-X garbage seen");
        #(t_fall + WAKE - $realtime + 1.0);
        edges(8);
        // re-enable mid-cycle (after this edge's word is recorded at +6.5 ns)
        // so the monitor and the scoreboard start on the same word
        @(posedge clk); #8.0; bfm.sb_clear(); seen.delete(); mon_en = 1;
        edges(50);
        check(seen.size() >= 49, $sformatf("after re-wake monitor saw %0d words", seen.size()));
        bfm.wake_garbage = 0;
        $display("pdwn checks done at %t", $realtime);

        // ---- clock checks
        check(bfm.clk_warn_count == 0, $sformatf("%0d clock warnings at 50 MSPS", bfm.clk_warn_count));
        half = 500.0 / 65.0;                        // 65 MSPS: no warning
        edges(40);
        check(bfm.clk_warn_count == 0, "clock warning at 65 MSPS");
        half = 6.25;                                // 80 MSPS: too fast for -65
        edges(5);
        warn0 = bfm.clk_warn_count;
        check(warn0 > 0, "no warning at 80 MSPS");
        half = 125.0;                               // 4 MSPS: too slow
        edges(4);
        check(bfm.clk_warn_count > warn0, "no warning at 4 MSPS");
        half = 10.0;
        edges(10);
        $display("expected clock warnings above: %0d", bfm.clk_warn_count);

        check(bfm.sb_dropped == 0, "scoreboard dropped records");
        check(mon_words > 5000, $sformatf("monitor matched only %0d words", mon_words));
        $display("monitor matched %0d words, BFM converted %0d samples", mon_words, bfm.n_samples);
        if (errors == 0) $display("PASS");
        else             $display("FAIL: %0d errors", errors);
        $finish;
    end

    initial begin
        #5ms $display("FAIL: timeout"); $finish;
    end
endmodule
