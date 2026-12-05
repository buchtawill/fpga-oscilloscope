// tb_pkg.sv: class library of the ad9215_capture testbench (tb_top).
//   axil_master   AXI4-Lite write / read / poll (random channel delays, serialized)
//   axis_sink     random TREADY (ready %, burst stalls, hold), collects packets -> mailbox
//   adc_monitor   samples the ADC pins (D, OR) every adc_clk rise: history of what went
//                 INTO the DUT, with prefix sums for O(1) window sums
//   record        one AXIS packet, parsed into header / samples / trailer
//   acq_cfg       randomizable acquisition + test-source config (constraints, post_randomize
//                 keeps the record span bounded)
//   rec_exp       what a record must look like (config, live source, AFE pins, seq, abort,
//                 trigger kind, arm window)
//   ref_model     independent model: source (ADC pin history or test-pattern formulas),
//                 decimation (sample / average / peak), trigger rules. Finds the record in
//                 the source stream (alignment search, no DUT peeking) and checks every
//                 header field, every sample word, the trigger sample, the trailer
//   env           builds / connects everything, register shadow, record checking, coverage
//   test_base + tests/test_*.sv (included at the end), create_test() from test_list.svh
// Errors: tb_error() counts into g_errors (also used by the SVA in tb_sva.sv).
`timescale 1ns / 1ps
package tb_pkg;
    timeunit 1ns;
    timeprecision 1ps;
    import ad9215_tb_regs_pkg::*;

    // ================================================================ error accounting
    int unsigned g_errors = 0;
    int unsigned g_checks = 0;

    function automatic void tb_error(input string msg);
        g_errors++;
        if (g_errors <= 60) $error("[%0t] %s", $realtime, msg);
        else if (g_errors == 61) $display("tb_error: further errors suppressed");
    endfunction

    function automatic void tb_check(input bit cond, input string msg);
        g_checks++;
        if (!cond) tb_error(msg);
    endfunction

    // ================================================================ constants
    localparam int HDR_W = 16;      // header words
    localparam int TRL_W = 12;      // trailer words

    localparam int PAT_ADC = 0, PAT_CONST = 1, PAT_RAMP = 2, PAT_SAW = 3, PAT_SQUARE = 4,
                   PAT_TRI = 5, PAT_SINE = 6, PAT_PRBS = 7,
                   PAT_SQD = 8, PAT_TRI2 = 9, PAT_SIN2 = 10;   // waveform generator (p2p)
    // test-source pattern families
    function automatic bit is_legacy_dds(input int k); return k >= PAT_SAW && k <= PAT_SINE;  endfunction
    function automatic bit is_gen(input int k);        return k >= PAT_SQD && k <= PAT_SIN2;  endfunction
    function automatic bit is_dds(input int k);        return is_legacy_dds(k) || is_gen(k); endfunction
    localparam int DM_SAMPLE = 0, DM_AVG = 1, DM_PEAK = 2;
    localparam int TS_LEVEL = 0, TS_EXT = 1, TS_SW = 2;
    localparam int SL_RISE = 0, SL_FALL = 1, SL_EITHER = 2;
    // expected trigger kind
    localparam int TE_ANY = 0, TE_LEVEL = 1, TE_EXT = 2, TE_AUTO = 3, TE_FORCED = 4;
    // expected abort outcome
    localparam int AB_NO = 0, AB_YES = 1, AB_ANY = 2;
    // DDS phase increments used by the tests are multiples of 2^GRID_LOG2, so the
    // free-running phase accumulator is always on that grid (4096 candidate phases)
    localparam int  GRID_LOG2 = 20;
    localparam int  PRBS_PERIOD = 32767;
    localparam real LSB_V = 2.0 / 1024.0;       // BFM default span 2 V p-p
    localparam int  ACQ_IDLE = 0, ACQ_FILL = 1, ACQ_WAIT = 2, ACQ_POST = 3, ACQ_DONE = 4;

    function automatic logic [31:0] fld(input longint v, input int lsb, input logic [31:0] mask);
        return (32'(v) << lsb) & mask;
    endfunction
    function automatic longint fget(input logic [31:0] r, input int lsb, input logic [31:0] mask);
        return (r & mask) >> lsb;
    endfunction
    // signed sample value of a word (OR bit masked)
    function automatic int sval(input bit [15:0] w);
        return int'($signed({w[15:1], 1'b0}));
    endfunction
    function automatic int sx10(input longint v);
        bit [9:0] b;
        b = v[9:0];
        return int'($signed(b));
    endfunction
    function automatic int imax(input int a, input int b); return (a > b) ? a : b; endfunction

    // ================================================================ ADC analog API
    // Implemented in tb_top (calls into the ad9215_bfm instance).
    virtual class adc_api;
        pure virtual task set_dc(input real v);
        pure virtual task set_sine(input real amp, input real freq, input real offs);
        pure virtual task set_square(input real amp, input real freq, input real offs);
        pure virtual task set_triangle(input real amp, input real freq, input real offs);
        pure virtual task set_noise(input real lsb_rms);
        pure virtual task set_seed(input int s);
        pure virtual task use_queue();
        pure virtual task push_analog(input real v);
        pure virtual function int queue_size();
    endclass

    // ================================================================ AXI4-Lite master
    class axil_master;
        virtual axil_if vif;
        semaphore       lock;
        int             max_delay = 2;      // random valid / ready delays 0..max_delay

        function new(virtual axil_if v);
            vif  = v;
            lock = new(1);
        endfunction

        // full 32-bit writes only (WSTRB = 4'hF): the core's registers are 32-bit access
        // only (checked by a_wstrb_full in tb_sva.sv)
        task write(input logic [7:0] a, input logic [31:0] d);
            logic [1:0] resp;
            lock.get();
            fork
                begin
                    repeat ($urandom_range(max_delay)) @(posedge vif.clk);
                    vif.awaddr  <= a;
                    vif.awvalid <= 1'b1;
                    do @(posedge vif.clk); while (vif.awready !== 1'b1);
                    vif.awvalid <= 1'b0;
                end
                begin
                    repeat ($urandom_range(max_delay)) @(posedge vif.clk);
                    vif.wdata  <= d;
                    vif.wstrb  <= 4'hF;
                    vif.wvalid <= 1'b1;
                    do @(posedge vif.clk); while (vif.wready !== 1'b1);
                    vif.wvalid <= 1'b0;
                end
            join
            repeat ($urandom_range(max_delay)) @(posedge vif.clk);
            vif.bready <= 1'b1;
            do @(posedge vif.clk); while (vif.bvalid !== 1'b1);
            resp = vif.bresp;
            vif.bready <= 1'b0;
            lock.put();
            if (resp !== 2'b00) tb_error($sformatf("AXI-Lite write 0x%02h: BRESP %b", a, resp));
        endtask

        task read(input logic [7:0] a, output logic [31:0] d);
            logic [1:0] resp;
            lock.get();
            repeat ($urandom_range(max_delay)) @(posedge vif.clk);
            vif.araddr  <= a;
            vif.arvalid <= 1'b1;
            do @(posedge vif.clk); while (vif.arready !== 1'b1);
            vif.arvalid <= 1'b0;
            repeat ($urandom_range(max_delay)) @(posedge vif.clk);
            vif.rready <= 1'b1;
            do @(posedge vif.clk); while (vif.rvalid !== 1'b1);
            d    = vif.rdata;
            resp = vif.rresp;
            vif.rready <= 1'b0;
            lock.put();
            if (resp !== 2'b00) tb_error($sformatf("AXI-Lite read 0x%02h: RRESP %b", a, resp));
            if ($isunknown(d))  tb_error($sformatf("AXI-Lite read 0x%02h: X in RDATA %h", a, d));
        endtask
    endclass

    // ================================================================ ADC pin monitor
    class adc_monitor;
        virtual pins_if vif;
        bit             offset_bin = 1'b1;  // shadow of ADC_CTRL.OFFSET_BIN (conversion)
        bit [11:0]      hist[$];            // {invalid, or, code[9:0] (two's complement)}
        longint         psum[$];            // prefix sums over hist (size hist + 1)
        int             por[$];
        int             pinv[$];
        longint         base = 0;           // absolute index of hist[0]
        int             max_len = 1 << 21;

        function new(virtual pins_if v);
            vif = v;
            psum.push_back(0);
            por.push_back(0);
            pinv.push_back(0);
        endfunction

        // absolute index of the newest sample; samples are taken at each adc_clk rise,
        // exactly when the DUT's IOB flops capture the pins
        function longint now();     return base + hist.size() - 1; endfunction
        function longint end_idx(); return base + hist.size();     endfunction

        task run();
            logic [9:0] d;
            logic       o;
            bit         inv;
            bit [9:0]   code;
            forever begin
                @(posedge vif.adc_clk);
                d   = vif.adc_d;
                o   = vif.adc_or;
                inv = $isunknown({d, o});
                code = inv ? 10'd0 : (offset_bin ? {~d[9], d[8:0]} : d);
                if (inv) o = 1'b0;
                hist.push_back({inv, o, code});
                psum.push_back(psum[psum.size() - 1] + sx10(code));
                por.push_back(por[por.size() - 1] + int'(o));
                pinv.push_back(pinv[pinv.size() - 1] + int'(inv));
                if (hist.size() > max_len) begin
                    void'(hist.pop_front());
                    void'(psum.pop_front());
                    void'(por.pop_front());
                    void'(pinv.pop_front());
                    base++;
                end
            end
        endtask

        function bit get(input longint abs_i, output int code, output bit ovr);
            longint k;
            k = abs_i - base;
            if (k < 0 || k >= hist.size()) return 0;
            if (hist[k][11]) return 0;
            code = sx10(hist[k][9:0]);
            ovr  = hist[k][10];
            return 1;
        endfunction

        // window [s, s+W): sum, OR, last code; 0 if not (fully) in history or invalid
        function bit win(input longint s, input int W, output longint sum, output bit ovr,
                         output int last);
            longint ks, ke;
            ks = s - base;
            ke = ks + W;
            if (ks < 0 || ke > hist.size()) return 0;
            if (pinv[ke] != pinv[ks]) return 0;
            sum  = psum[ke] - psum[ks];
            ovr  = (por[ke] != por[ks]);
            last = sx10(hist[ke - 1][9:0]);
            return 1;
        endfunction
    endclass

    // ================================================================ record (one packet)
    class record;
        bit [15:0] w[$];
        longint    tlast_h;         // adc_monitor index when TLAST was accepted
        // header
        bit [15:0] flags;
        int        seq;
        longint    n, pre, ts;
        int        dfac;
        bit [15:0] w11;
        // samples
        bit [15:0] smp[$];
        // trailer
        int        tmin, tmax;
        longint    tor, tsum, tsent;
        bit [15:0] tstat, trsv;
        // ref model result
        bit        aligned;
        longint    c;               // source candidate (ADC: absolute index of the window grid origin)
        int        p;               // stream word index of sample 0
        bit        c_is_time;       // c is an adc_monitor index (ADC source)
        bit        unique_c;        // alignment unambiguous (timestamp-predicted or one match)

        function bit parse();
            int L, ns;
            L = w.size();
            if (L < HDR_W + TRL_W) return 0;
            flags = w[0];
            seq   = w[1];
            n     = {w[3], w[2]};
            pre   = {w[5], w[4]};
            ts    = {w[9], w[8], w[7], w[6]};
            dfac  = w[10];
            w11   = w[11];
            ns    = L - HDR_W - TRL_W;
            smp.delete();
            for (int i = 0; i < ns; i++) smp.push_back(w[HDR_W + i]);
            tmin  = int'($signed(w[L - 12]));
            tmax  = int'($signed(w[L - 11]));
            tor   = {w[L - 9], w[L - 10]};
            tsum  = {w[L - 5], w[L - 6], w[L - 7], w[L - 8]};
            tsent = {w[L - 3], w[L - 4]};
            tstat = w[L - 2];
            trsv  = w[L - 1];
            return 1;
        endfunction

        function bit forced();   return flags[9]; endfunction
        function bit auto_trig(); return flags[8]; endfunction
        function bit complete();  return tstat[0]; endfunction
        function bit aborted();   return tstat[1]; endfunction
        function string sprint();
            return $sformatf("seq %0d n %0d pre %0d sent %0d ts %0d flags %h status %h",
                             seq, n, pre, smp.size(), ts, flags, tstat);
        endfunction
    endclass

    // ================================================================ AXIS sink
    class axis_sink;
        virtual axis_if vif;
        adc_monitor     mon;
        mailbox #(record) mb;
        int             ready_pct = 100;    // P(TREADY) per cycle when not stalling
        int             stall_pct = 0;      // P(start a stall burst) per cycle
        int             stall_max = 0;      // burst length 0..stall_max cycles
        bit             hold = 0;           // TREADY low while set
        bit [15:0]      cur[$];             // words of the packet in progress
        int             npkts = 0;
        longint         beats = 0;

        function new(virtual axis_if v, adc_monitor m);
            vif = v;
            mon = m;
            mb  = new();
        endfunction

        function void set_backpressure(input int rdy, input int spct = 0, input int smax = 0);
            ready_pct = rdy;
            stall_pct = spct;
            stall_max = smax;
        endfunction

        task run();
            int    stall_left = 0;
            bit    rdy;
            record r;
            forever begin
                @(posedge vif.clk);
                if (vif.tvalid === 1'b1 && vif.tready === 1'b1) begin
                    cur.push_back(vif.tdata);
                    beats++;
                    if (vif.tlast === 1'b1) begin
                        r = new();
                        r.w = cur;
                        r.tlast_h = mon.now();
                        cur.delete();
                        npkts++;
                        mb.put(r);
                    end
                end
                if (hold) rdy = 0;
                else if (stall_left > 0) begin
                    stall_left--;
                    rdy = 0;
                end else if (stall_max > 0 && $urandom_range(99) < stall_pct) begin
                    stall_left = $urandom_range(stall_max);
                    rdy = 0;
                end else rdy = ($urandom_range(99) < ready_pct);
                vif.tready <= rdy;
            end
        endtask
    endclass

    // ================================================================ acquisition config
    class acq_cfg;
        int depth = 4096;
        int max_span = 1 << 16;     // full-rate samples per record (sim time bound)
        // acquisition (snapshotted at ARM)
        rand int unsigned pre_len, post_len, holdoff, auto_timeout;
        rand bit [1:0]    decim_mode;
        rand bit [3:0]    avg_log2;
        rand bit [15:0]   decim_factor;
        rand bit [1:0]    trig_src, slope;
        rand bit          auto_en;
        rand int          level;    // Q15
        rand int          hyst;
        // test source (live)
        rand bit [3:0]    pattern;
        rand int          phase_k;  // TEST_PHASE_INC = phase_k << GRID_LOG2
        rand int          amp, offs, cst;
        rand int          p2p;      // TEST_P2P (patterns 8-10)
        rand int          duty;     // TEST_DUTY.HIGH_FRACTION_Q16

        // Value classes are picked in pre_randomize (weighted, $urandom) and applied as
        // soft implications (a test's inline constraints win): xsim 2024.1 does not honour `dist` weights in this multi-variable
        // problem (e.g. HOLDOFF 0 with weight 4/7 was ~never drawn).
        int b_pre, b_post, b_hold, b_fac, b_hyst, b_pat, b_amp;

        function int pick(input int w[$]);
            int tot, r;
            tot = 0;
            foreach (w[i]) tot += w[i];
            r = $urandom_range(tot - 1);
            foreach (w[i]) begin
                if (r < w[i]) return i;
                r -= w[i];
            end
            return 0;
        endfunction

        function void pre_randomize();
            b_pre  = pick('{1, 2, 6});          // 0, 1..15, 16..depth
            b_post = pick('{1, 2, 6});          // 1, 2..15, 16..depth
            b_hold = pick('{4, 2, 1});          // 0, 1..64, 65..2000
            b_fac  = pick('{1, 1, 3, 2, 1});    // 0, 1, 2..8, 9..64, 65..300
            b_hyst = pick('{1, 3, 1});          // 0, 1..512, 513..4000
            b_pat  = pick('{5, 1, 2, 4, 1, 1, 4}); // ADC, const, ramp, DDS 3..6, PRBS, reserved 11..15, generator 8..10
            b_amp  = pick('{4, 1});             // 0..500, 501..900
        endfunction

        constraint c_len {
            post_len inside {[1:depth]};
            pre_len  <= depth - post_len;
            soft (b_pre == 0)  -> pre_len == 0;
            soft (b_pre == 1)  -> pre_len inside {[1:15]};
            soft (b_pre == 2)  -> pre_len >= 16;
            soft (b_post == 0) -> post_len == 1;
            soft (b_post == 1) -> post_len inside {[2:15]};
            soft (b_post == 2) -> post_len >= 16;
            soft (b_hold == 0) -> holdoff == 0;
            soft (b_hold == 1) -> holdoff inside {[1:64]};
            soft (b_hold == 2) -> holdoff inside {[65:2000]};
            auto_timeout inside {[1:3000]};
        }
        constraint c_decim {
            decim_mode inside {DM_SAMPLE, DM_AVG, DM_PEAK};
            avg_log2 <= 10;
            decim_factor <= 300;
            soft (b_fac == 0) -> decim_factor == 0;
            soft (b_fac == 1) -> decim_factor == 1;
            soft (b_fac == 2) -> decim_factor inside {[2:8]};
            soft (b_fac == 3) -> decim_factor inside {[9:64]};
            soft (b_fac == 4) -> decim_factor inside {[65:300]};
            (decim_mode == DM_PEAK) -> decim_factor >= 2;
            (decim_mode == DM_PEAK) -> decim_factor <= 64;
        }
        constraint c_trig {
            trig_src inside {TS_LEVEL, TS_EXT, TS_SW};
            soft trig_src inside {TS_LEVEL, TS_SW};    // ext needs trig_in stimulus: tests ask for it
            slope inside {SL_RISE, SL_FALL, SL_EITHER};
            level inside {[-12000:12000]};
            hyst inside {[0:4000]};
            soft (b_hyst == 0) -> hyst == 0;
            soft (b_hyst == 1) -> hyst inside {[1:512]};
            soft (b_hyst == 2) -> hyst inside {[513:4000]};
        }
        constraint c_src {
            soft (b_pat == 0) -> pattern == PAT_ADC;
            soft (b_pat == 1) -> pattern == PAT_CONST;
            soft (b_pat == 2) -> pattern == PAT_RAMP;
            soft (b_pat == 3) -> pattern inside {[PAT_SAW:PAT_SINE]};
            soft (b_pat == 4) -> pattern == PAT_PRBS;
            soft (b_pat == 5) -> pattern >= 11;
            soft (b_pat == 6) -> pattern inside {[PAT_SQD:PAT_SIN2]};
            p2p inside {[0:2047]};
            soft (b_amp == 0) -> p2p <= 1000;
            soft (b_amp == 1) -> p2p > 1000;
            duty inside {[0:70000]};
            phase_k inside {[1:300]};
            amp inside {[0:900]};
            soft (b_amp == 0) -> amp <= 500;
            soft (b_amp == 1) -> amp > 500;
            offs inside {[-300:300]};
            cst  inside {[-512:511]};
            // keep the alignment search of the ref model cheap
            (pattern == PAT_PRBS) -> (decim_mode != DM_AVG || avg_log2 <= 2);
            (pattern == PAT_PRBS && decim_mode == DM_PEAK) -> decim_factor <= 8;
            (pattern inside {[3:6], [8:10]} && decim_mode == DM_AVG) -> avg_log2 <= 6;
            (pattern inside {[3:6], [8:10]} && decim_mode == DM_PEAK) -> decim_factor <= 16;
        }

        // full-rate samples per decimated word
        function real span_per_word();
            case (decim_mode)
                DM_AVG:  return real'(1 << avg_log2);
                DM_PEAK: return real'(decim_factor) / 2.0;
                default: return (decim_factor < 2) ? 1.0 : real'(decim_factor);
            endcase
        endfunction

        function void post_randomize();
            fit_span();
        endfunction

        // shrink the record so (pre + post) * span_per_word <= max_span
        function void fit_span();
            longint maxw;
            maxw = longint'(real'(max_span) / span_per_word());
            if (maxw < 2) maxw = 2;
            if (longint'(pre_len) + post_len > maxw) begin
                post_len = (post_len > maxw / 2) ? int'(maxw / 2) : post_len;
                if (post_len < 1) post_len = 1;
                pre_len  = (longint'(pre_len) > maxw - post_len) ? int'(maxw - post_len) : pre_len;
            end
            // the wait for a trigger (holdoff, auto timeout) is bounded the same way
            if (longint'(holdoff) > maxw)      holdoff      = int'(maxw / 2);
            if (longint'(auto_timeout) > maxw) auto_timeout = int'(maxw / 2) + 1;
        endfunction

        function longint inc();     return longint'(phase_k) << GRID_LOG2; endfunction
        function int kind();
            return (pattern >= 11) ? PAT_ADC : int'(pattern);
        endfunction

        function acq_cfg copy();
            acq_cfg c = new();
            c.depth = depth;   c.max_span = max_span;
            c.pre_len = pre_len;   c.post_len = post_len;   c.holdoff = holdoff;
            c.auto_timeout = auto_timeout;   c.decim_mode = decim_mode;
            c.avg_log2 = avg_log2; c.decim_factor = decim_factor;
            c.trig_src = trig_src; c.slope = slope; c.auto_en = auto_en;
            c.level = level;   c.hyst = hyst;   c.pattern = pattern;   c.phase_k = phase_k;
            c.amp = amp;   c.offs = offs;   c.cst = cst;   c.p2p = p2p;   c.duty = duty;
            return c;
        endfunction

        // a quiet default: ADC source, SW trigger, no decimation
        function void set_default(input int pre = 64, input int post = 64);
            pre_len = pre;   post_len = post;   holdoff = 0;   auto_timeout = 1000;
            decim_mode = DM_SAMPLE;   avg_log2 = 0;   decim_factor = 0;
            trig_src = TS_SW;   slope = SL_RISE;   auto_en = 0;   level = 0;   hyst = 256;
            pattern = PAT_ADC;   phase_k = 16;   amp = 256;   offs = 0;   cst = 0;
            p2p = 512;   duty = 32768;
        endfunction

        function string sprint();
            return $sformatf("pre %0d post %0d hold %0d auto %0d/%0d dm %0d avg %0d df %0d src %0d slope %0d lvl %0d hyst %0d pat %0d k %0d amp %0d off %0d cst %0d p2p %0d duty %0d",
                pre_len, post_len, holdoff, auto_en, auto_timeout, decim_mode, avg_log2,
                decim_factor, trig_src, slope, level, hyst, pattern, phase_k, amp, offs, cst, p2p, duty);
        endfunction
    endclass

    // ================================================================ expected record
    class rec_exp;
        acq_cfg cfg;
        int     kind;               // resolved source pattern (PAT_*)
        bit [5:0] afe;                      // expected AFE pin state (header flags[5:0])
        int     seq;
        int     abort_mode = AB_NO;
        int     trig = TE_ANY;
        bit     tight = 0;          // arm time known: [h_lo, h_hi] (adc_monitor index)
        longint h_lo = 0, h_hi = 0;
        int     arm_margin = 16;    // tight check: arm searched in [h_lo, h_hi] +- this
        longint ext_edge = -1;      // adc_monitor index of a trig_in rising edge
        bit     check_samples = 1;
        bit     counts = 1;         // a COMPLETE packet increments REC_COUNT / seq (0: abort
                                    // during the trailer, the packet is complete but not counted)
    endclass

    // ================================================================ reference model
    class ref_model;
        adc_monitor mon;
        int         sine_tab[1024];
        int         sine_q16[1024];    // round(65536 sin((2i+1) pi / 4096)), from $sin (independent of the .mem)
        int         prbs_tab[PRBS_PERIOD];
        longint     lat[3];         // per decim mode: (write time of a word) - ts, learned
        bit         lat_ok[3];
        int         n_tight_checked = 0, n_level_checked = 0, n_ambiguous = 0;

        function new(adc_monitor m);
            bit [14:0] s;
            mon = m;
            // sine pattern: value at the centre of each of 1024 phase bins (phase[31:22])
            for (int k = 0; k < 1024; k++)
                sine_tab[k] = int'($floor(32767.0 * $sin(2.0 * 3.14159265358979323846 * (real'(k) + 0.5) / 1024.0) + 0.5));
            for (int i = 0; i < 1024; i++)
                sine_q16[i] = int'($floor(65536.0 * $sin(real'(2 * i + 1) * 3.14159265358979323846 / 4096.0) + 0.5));
            // PRBS-15 x^15 + x^14 + 1 from 0x7FFF, 10 steps per sample, sample = state[9:0]
            s = 15'h7FFF;
            for (int k = 0; k < PRBS_PERIOD; k++) begin
                prbs_tab[k] = sx10(s[9:0]);
                for (int j = 0; j < 10; j++) s = {s[13:0], s[14] ^ s[13]};
            end
        endfunction

        // ---------------------------------------------------------- source
        function void dds(input int kind, input bit [31:0] phase, input int amp, input int offs,
                          output int code, output bit ovr);
            bit [15:0] ph, tri_u;
            int        wave, v;
            longint    prod;
            ph = phase[31:16];
            case (kind)
                PAT_SAW:    wave = int'(ph) - 32768;
                PAT_SQUARE: wave = ph[15] ? -32767 : 32767;
                PAT_TRI: begin
                    tri_u = ph[15] ? 16'h7FFF - {ph[14:0], 1'b0} : 16'h8000 + {ph[14:0], 1'b0};
                    wave  = int'($signed(tri_u));
                end
                default:    wave = sine_tab[phase[31:22]];
            endcase
            prod = longint'(amp) * longint'(wave);
            v    = int'((prod + 64'sd16384) >>> 15) + offs;
            ovr  = 1'b0;
            if (v > 511)       begin v = 511;  ovr = 1'b1; end
            else if (v < -512) begin v = -512; ovr = 1'b1; end
            code = v;
        endfunction

        function bit has_or(input int kind);
            return (kind == PAT_ADC) || is_dds(kind);
        endfunction

        // bit-exact model of rtl/ad9215_sine_lut.sv (Q2.16 sine of the 32-bit phase):
        // quarter table centred on the bins, mirrored index ~i, sign from phase[31]
        function int lut_sine(input bit [31:0] phase);
            bit [9:0] idx;
            idx = phase[30] ? ~phase[29:20] : phase[29:20];
            return phase[31] ? -sine_q16[idx] : sine_q16[idx];
        endfunction

        // waveform generator (patterns 8-10): Q2.16 wave, offs + floor(p2p * w / 2^17 + 1/2), sat
        function int gen_wave(input int kind, input bit [31:0] phase, input int duty);
            int q;
            case (kind)
                PAT_SQD:  return (longint'(phase[31:16]) < longint'(duty)) ? 65536 : -65536;
                PAT_TRI2: begin
                    q = int'(phase[30:15]) * 2;
                    return phase[31] ? 65536 - q : q - 65536;
                end
                default:  return lut_sine(phase);
            endcase
        endfunction
        function void gen(input int kind, input bit [31:0] phase, input int p2p, input int duty,
                          input int offs, output int code, output bit ovr);
            longint prod;
            int v;
            prod = longint'(p2p) * longint'(gen_wave(kind, phase, duty));
            v    = int'((prod + 64'sd65536) >>> 17) + offs;
            ovr  = 1'b0;
            if (v > 511)       begin v = 511;  ovr = 1'b1; end
            else if (v < -512) begin v = -512; ovr = 1'b1; end
            code = v;
        endfunction

        // full-rate sample i of candidate c
        function bit full(input rec_exp x, input longint c, input longint i,
                          output int code, output bit ovr);
            longint k;
            bit [31:0] ph;
            ovr = 1'b0;
            case (x.kind)
                PAT_ADC:   return mon.get(c + i, code, ovr);
                PAT_CONST: code = x.cfg.cst;
                PAT_RAMP:  code = sx10(c + i);
                PAT_PRBS: begin
                    k = (c + i) % PRBS_PERIOD;
                    if (k < 0) k += PRBS_PERIOD;
                    code = prbs_tab[k];
                end
                default: begin
                    ph = 32'(c << GRID_LOG2) + 32'(i * x.cfg.inc());
                    if (is_gen(x.kind)) gen(x.kind, ph, x.cfg.p2p, x.cfg.duty, x.cfg.offs, code, ovr);
                    else                dds(x.kind, ph, x.cfg.amp, x.cfg.offs, code, ovr);
                end
            endcase
            return 1;
        endfunction

        function int ncand(input int kind);
            case (kind)
                PAT_CONST: return 1;
                PAT_RAMP:  return 1024;
                PAT_PRBS:  return PRBS_PERIOD;
                default:   return 1 << (32 - GRID_LOG2);
            endcase
        endfunction

        // ---------------------------------------------------------- decimation
        function int win_len(input acq_cfg c);
            case (c.decim_mode)
                DM_AVG:  return 1 << c.avg_log2;
                DM_PEAK: return (c.decim_factor < 2) ? 2 : int'(c.decim_factor);
                default: return (c.decim_factor < 1) ? 1 : int'(c.decim_factor);
            endcase
        endfunction
        function int wpw(input acq_cfg c); return (c.decim_mode == DM_PEAK) ? 2 : 1; endfunction

        function longint fdiv(input longint a, input longint b);   // floor division
            longint q;
            q = a / b;
            if ((a % b != 0) && ((a < 0) != (b < 0))) q -= 1;   // (xsim 2024.1: q-- on a longint truncates to 32 bits)
            return q;
        endfunction

        // average normalization: round_half_up(sum * 32 / 2^n), saturated to 15 bits
        function int avg_norm(input longint sum, input int n);
            longint r;
            if (n <= 5) r = sum <<< (5 - n);
            else        r = (sum + (64'sd1 <<< (n - 6))) >>> (n - 5);
            if (r > 16383)  r = 16383;
            if (r < -16384) r = -16384;
            return int'(r);
        endfunction

        // decimated stream word q of candidate c (q may be negative)
        function bit dword(input rec_exp x, input longint c, input longint q, output bit [15:0] w);
            int     W, code, mn, mx, last, val;
            longint s, sum;
            bit     o, ovr;
            W = win_len(x.cfg);
            if (x.cfg.decim_mode == DM_PEAK) s = fdiv(q, 2) * W;
            else                             s = q * W;
            ovr = 0;
            if (x.kind == PAT_ADC && x.cfg.decim_mode != DM_PEAK) begin
                if (!mon.win(c + s, W, sum, ovr, last)) return 0;
                if (x.cfg.decim_mode == DM_AVG) val = avg_norm(sum, x.cfg.avg_log2);
                else                            val = last * 32;
            end else if (x.cfg.decim_mode == DM_AVG) begin
                sum = 0;
                for (int j = 0; j < W; j++) begin
                    if (!full(x, c, s + j, code, o)) return 0;
                    sum += code;
                    ovr |= o;
                end
                val = avg_norm(sum, x.cfg.avg_log2);
            end else if (x.cfg.decim_mode == DM_PEAK) begin
                mn = 511;
                mx = -512;
                for (int j = 0; j < W; j++) begin
                    if (!full(x, c, s + j, code, o)) return 0;
                    if (code < mn) mn = code;
                    if (code > mx) mx = code;
                    ovr |= o;
                end
                val = (q % 2 == 0) ? mn * 32 : mx * 32;
            end else begin
                if (!full(x, c, s + W - 1, last, o)) return 0;
                ovr = o;
                if (has_or(x.kind))
                    for (int j = 0; j < W - 1; j++) begin
                        if (!full(x, c, s + j, code, o)) return 0;
                        ovr |= o;
                    end
                val = last * 32;
            end
            w = {val[14:0], ovr};
            return 1;
        endfunction

        // number of leading record samples that match candidate (c, p)
        function int match_len(input record r, input rec_exp x, input longint c, input int p);
            bit [15:0] w;
            for (int i = 0; i < r.smp.size(); i++)
                if (!dword(x, c, i + p, w) || w !== r.smp[i]) return i;
            return r.smp.size();
        endfunction

        // write time of the trigger word relative to the candidate origin c
        function longint trig_write_off(input rec_exp x, input longint pre, input int p);
            longint qT;
            int W;
            qT = pre + p;
            W  = win_len(x.cfg);
            return fdiv(qT, wpw(x.cfg)) * W + W - 1 +
                   ((x.cfg.decim_mode == DM_PEAK && (qT % 2 != 0)) ? 1 : 0);
        endfunction

        // find the record in the source stream: sets r.c / r.p / r.aligned
        function bit align(record r, rec_exp x);
            int     ns, P, m, best, nmatch, W;
            longint lo, hi, best_c, cc;
            int     best_p;
            ns = r.smp.size();
            P  = (x.cfg.decim_mode == DM_PEAK) ? 2 : 1;
            W  = win_len(x.cfg);
            r.c_is_time = (x.kind == PAT_ADC);
            best = -1;
            // 1. ADC: timestamp-predicted candidate (latency learned on an earlier record)
            //    (peak mode: both pair phases are tried; if both match, e.g. on a flat
            //    noisy stretch, the position is ambiguous and the trigger checks are skipped)
            if (x.kind == PAT_ADC && lat_ok[x.cfg.decim_mode]) begin
                nmatch = 0;
                for (int p = P - 1; p >= 0; p--) begin
                    cc = r.ts + lat[x.cfg.decim_mode] - trig_write_off(x, r.pre, p);
                    m  = match_len(r, x, cc, p);
                    if (m == ns) begin
                        r.c = cc; r.p = p; r.aligned = 1;
                        nmatch++;
                    end
                end
                if (nmatch > 0) begin
                    r.unique_c = (nmatch == 1);
                    return 1;
                end
            end
            // 2. full search
            if (x.kind == PAT_ADC) begin
                lo = x.h_lo - 64;
                if (lo < mon.base) lo = mon.base;
                // the record's last window ends before the packet arrived (candidates
                // whose data is not in the history fail in match_len)
                hi = mon.end_idx() - W;
            end else begin
                lo = 0;
                hi = ncand(x.kind) - 1;
            end
            nmatch = 0;
            for (longint c = lo; c <= hi; c++) begin
                for (int p = 0; p < P; p++) begin
                    m = match_len(r, x, c, p);
                    if (m > best) begin best = m; best_c = c; best_p = p; end
                    if (m == ns) begin
                        nmatch++;
                        if (nmatch == 1) begin r.c = c; r.p = p; end
                    end
                end
                if (nmatch >= 2) break;
            end
            if (nmatch == 0) begin
                tb_error($sformatf("ref: record not found in the source stream (kind %0d, %0d samples, best candidate matched %0d) %s",
                                   x.kind, ns, best, r.sprint()));
                report_mismatch(r, x, best_c, best_p);
                return 0;
            end
            r.aligned  = 1;
            r.unique_c = (nmatch == 1);
            if (x.kind == PAT_ADC) begin
                if (lat_ok[x.cfg.decim_mode])
                    tb_error($sformatf("ref: timestamp %0d inconsistent with the sample position (expected %0d)",
                                       r.ts, r.c + trig_write_off(x, r.pre, r.p) - lat[x.cfg.decim_mode]));
                else if (nmatch == 1 && ns >= 8) begin
                    lat[x.cfg.decim_mode]    = r.c + trig_write_off(x, r.pre, r.p) - r.ts;
                    lat_ok[x.cfg.decim_mode] = 1;
                end
            end
            return 1;
        endfunction

        function void report_mismatch(record r, rec_exp x, longint c, int p);
            bit [15:0] w;
            int k = 0;
            for (int i = 0; i < r.smp.size() && k < 6; i++) begin
                if (!dword(x, c, i + p, w)) begin
                    $display("    sample %0d: source data not available", i);
                    k++;
                end else if (w !== r.smp[i]) begin
                    $display("    sample %0d: got %h (%0d) expected %h (%0d)", i, r.smp[i],
                             sval(r.smp[i]), w, sval(w));
                    k++;
                end
            end
        endfunction

        // ---------------------------------------------------------- trigger rules
        // masked stream value; 0 if unavailable
        function bit sv(input rec_exp x, input record r, input longint q, output int s);
            bit [15:0] w;
            if (!dword(x, r.c, q, w)) return 0;
            s = sval(w);
            return 1;
        endfunction

        // armed + crossing at trigger word qT, scanning back inside the record only
        // (record samples are all after the arm). 1 ok, 0 violated, 2 undetermined
        function int edge_ok(input rec_exp x, input record r, input longint qT, input bit rise);
            int s, lv, lo, hi;
            lv = x.cfg.level;
            lo = lv - x.cfg.hyst;
            hi = lv + x.cfg.hyst;
            if (!sv(x, r, qT, s)) return 2;
            if (rise ? (s < lv) : (s >= lv)) return 0;
            for (longint q = qT - 1; q >= r.p; q -= 1) begin   // (not q--: xsim longint bug)
                if (!sv(x, r, q, s)) return 2;
                if (rise) begin
                    if (s < lo)  return 1;
                    if (s >= lv) return 0;
                end else begin
                    if (s > hi)  return 1;
                    if (s < lv)  return 0;
                end
            end
            return 2;
        endfunction

        // exact replay from every possible arm point in the known arm window: the
        // record's trigger must be the first eligible one for one of them
        function void tight_check(input rec_exp x, input record r);
            int     W, P, s, idx, wait_cnt, kind_found;
            longint qT, a_lo, a_hi, qa, qtrig;
            bit     armr, armf, hold_ok, lvl, rise, fall, ok_any, unavailable;
            acq_cfg c;
            string  m_res[$];
            c  = x.cfg;
            W  = win_len(c);
            P  = wpw(c);
            qT = r.pre + r.p;
            a_lo = x.h_lo - x.arm_margin;
            a_hi = x.h_hi + x.arm_margin;
            ok_any = 0;
            unavailable = 0;
            // arm = start of a decimation window: r.c - m*W
            for (longint m = fdiv(r.c - a_hi + W - 1, W); r.c - m * W >= a_lo; m++) begin
                if (m < 0) continue;
                qa = -m * P;
                armr = 0; armf = 0; qtrig = -1; kind_found = 0;
                for (longint q = qa; q <= qT; q++) begin
                    if (!sv(x, r, q, s)) begin unavailable = 1; break; end
                    idx = q - qa;
                    rise = armr && (s >= c.level);
                    fall = armf && (s <  c.level);
                    if (idx >= c.pre_len) begin
                        wait_cnt = idx - c.pre_len;
                        hold_ok  = (wait_cnt >= c.holdoff);
                        case (c.slope)
                            SL_FALL:   lvl = fall;
                            SL_EITHER: lvl = rise || fall;
                            default:   lvl = rise;
                        endcase
                        lvl = lvl && (c.trig_src == TS_LEVEL);
                        if (hold_ok && lvl) begin qtrig = q; kind_found = TE_LEVEL; break; end
                        if (c.auto_en && wait_cnt >= c.auto_timeout && hold_ok) begin
                            qtrig = q; kind_found = TE_AUTO; break;
                        end
                    end
                    if (s < c.level - c.hyst) armr = 1; else if (rise) armr = 0;
                    if (s > c.level + c.hyst) armf = 1; else if (fall) armf = 0;
                end
                if (qtrig == qT && (kind_found == TE_AUTO) == r.auto_trig()) begin
                    ok_any = 1;
                    break;
                end
                m_res.push_back($sformatf("m %0d: trigger at word %0d (kind %0d)", m, qtrig, kind_found));
            end
            n_tight_checked++;
            if (!ok_any && !unavailable) begin
                tb_error($sformatf("ref: trigger at sample %0d is not the first eligible trigger after the arm (window %0d..%0d, c %0d, %s)",
                                   r.pre, x.h_lo, x.h_hi, r.c, r.sprint()));
                $display("    arm window %0d..%0d, W %0d P %0d, first m %0d, %0d replays", a_lo, a_hi, W, P,
                         fdiv(r.c - a_hi + W - 1, W), m_res.size());
                foreach (m_res[i]) $display("    replay %s", m_res[i]);
                for (longint q = -8 * P; q <= qT && q < 40; q++)
                    if (sv(x, r, q, s)) $display("    word %0d: %0d", q, s);
            end
        endfunction

        function void check_trigger(input rec_exp x, input record r);
            longint qT, hT;
            int     W, e_r, e_f;
            qT = r.pre + r.p;
            W  = win_len(x.cfg);
            if (!r.forced() && !r.auto_trig() && x.cfg.trig_src == TS_LEVEL) begin
                n_level_checked++;
                e_r = edge_ok(x, r, qT, 1);
                e_f = edge_ok(x, r, qT, 0);
                case (x.cfg.slope)
                    SL_FALL:   if (e_f == 0)
                        tb_error($sformatf("ref: falling trigger at sample %0d not a valid armed crossing (%s)", r.pre, r.sprint()));
                    SL_EITHER: if (e_r == 0 && e_f == 0)
                        tb_error($sformatf("ref: either-edge trigger at sample %0d not a valid armed crossing (%s)", r.pre, r.sprint()));
                    default:   if (e_r == 0)
                        tb_error($sformatf("ref: rising trigger at sample %0d not a valid armed crossing (%s)", r.pre, r.sprint()));
                endcase
            end
            if (x.tight && r.c_is_time && x.cfg.trig_src != TS_EXT && !r.forced())
                tight_check(x, r);
            if (x.ext_edge >= 0 && r.c_is_time && !r.forced() && !r.auto_trig()) begin
                hT = r.c + fdiv(qT, wpw(x.cfg)) * W + W - 1;
                if (hT < x.ext_edge - 24 || hT > x.ext_edge + W + 24)
                    tb_error($sformatf("ref: ext trigger sample at %0d, trig_in edge at %0d (window %0d)", hT, x.ext_edge, W));
            end
        endfunction

        // ---------------------------------------------------------- whole record
        function void check(record r, rec_exp x);
            acq_cfg c;
            int     ns, mn, mx;
            longint sm, oc;
            bit     exp_abort;
            c = x.cfg;
            r.aligned  = 0;
            r.unique_c = 0;
            if (!r.parse()) begin
                tb_error($sformatf("ref: packet of %0d words is shorter than header + trailer", r.w.size()));
                return;
            end
            ns = r.smp.size();
            // ---- header
            if (r.flags[5:0] !== x.afe)
                tb_error($sformatf("hdr: AFE flags %b, expected %b", r.flags[5:0], x.afe));
            if (r.flags[7:6] !== c.decim_mode)
                tb_error($sformatf("hdr: DECIM_MODE %0d, expected %0d", r.flags[7:6], c.decim_mode));
            if (r.flags[15:10] !== 0) tb_error($sformatf("hdr: flags reserved bits %h", r.flags));
            if (r.forced() && r.auto_trig()) tb_error("hdr: FORCED and AUTO_TRIG both set");
            case (x.trig)
                TE_LEVEL, TE_EXT: if (r.forced() || r.auto_trig())
                    tb_error($sformatf("hdr: expected a %s trigger, flags %h", (x.trig == TE_EXT) ? "ext" : "level", r.flags));
                TE_AUTO:   if (!r.auto_trig() || r.forced())
                    tb_error($sformatf("hdr: expected an auto trigger, flags %h", r.flags));
                TE_FORCED: if (!r.forced() || r.auto_trig())
                    tb_error($sformatf("hdr: expected a forced trigger, flags %h", r.flags));
                default: ;
            endcase
            if (r.auto_trig() && !c.auto_en) tb_error("hdr: AUTO_TRIG with auto mode off");
            if (r.seq != (x.seq & 16'hFFFF)) tb_error($sformatf("hdr: seq %0d, expected %0d", r.seq, x.seq & 16'hFFFF));
            if (r.n != longint'(c.pre_len) + c.post_len)
                tb_error($sformatf("hdr: n_samples %0d, expected %0d", r.n, longint'(c.pre_len) + c.post_len));
            if (r.pre != c.pre_len) tb_error($sformatf("hdr: pre_len %0d, expected %0d", r.pre, c.pre_len));
            if (r.dfac != c.decim_factor) tb_error($sformatf("hdr: DECIM_FACTOR %0d, expected %0d", r.dfac, c.decim_factor));
            if (r.w11 !== 16'(c.avg_log2)) tb_error($sformatf("hdr: word 11 %h, expected AVG_COUNT_LOG2 %0d", r.w11, c.avg_log2));
            for (int i = 12; i < HDR_W; i++)
                if (r.w[i] !== 0) tb_error($sformatf("hdr: reserved word %0d = %h", i, r.w[i]));
            // ---- trailer vs payload
            mn = 32'h7FFE; mx = -32768; sm = 0; oc = 0;
            foreach (r.smp[i]) begin
                if ($isunknown(r.smp[i])) tb_error($sformatf("sample %0d is X", i));
                if (sval(r.smp[i]) < mn) mn = sval(r.smp[i]);
                if (sval(r.smp[i]) > mx) mx = sval(r.smp[i]);
                sm += sval(r.smp[i]);
                oc += r.smp[i][0];
            end
            if (r.tmin != mn || r.tmax != mx)
                tb_error($sformatf("trl: min/max %0d/%0d, payload %0d/%0d", r.tmin, r.tmax, mn, mx));
            if (r.tor != oc)    tb_error($sformatf("trl: OR count %0d, payload %0d", r.tor, oc));
            if (r.tsum != sm)   tb_error($sformatf("trl: sum %0d, payload %0d", r.tsum, sm));
            if (r.tsent != ns)  tb_error($sformatf("trl: samples sent %0d, packet has %0d", r.tsent, ns));
            if (r.trsv !== 0)   tb_error($sformatf("trl: reserved word %h", r.trsv));
            if (r.tstat[15:3] !== 0) tb_error($sformatf("trl: status reserved bits %h", r.tstat));
            if (r.tstat[2] !== (oc != 0)) tb_error($sformatf("trl: ANY_OR %b with %0d OR samples", r.tstat[2], oc));
            if (r.complete() == r.aborted()) tb_error($sformatf("trl: status COMPLETE/ABORTED %b", r.tstat[1:0]));
            exp_abort = r.aborted();
            case (x.abort_mode)
                AB_NO:  if (r.aborted()) tb_error($sformatf("trl: unexpected ABORTED (%s)", r.sprint()));
                AB_YES: if (!r.aborted()) tb_error($sformatf("trl: expected ABORTED (%s)", r.sprint()));
                default: ;
            endcase
            if (r.complete() && ns != r.n)
                tb_error($sformatf("COMPLETE record has %0d samples, n_samples %0d", ns, r.n));
            if (r.aborted() && ns >= r.n && r.n > 0)
                tb_error($sformatf("ABORTED record has all %0d samples", ns));
            // ---- samples
            if (x.check_samples && ns > 0 && align(r, x)) begin
                for (int i = 0; i < ns; i++) begin : chk_s
                    bit [15:0] w;
                    if (!dword(x, r.c, i + r.p, w) || w !== r.smp[i]) begin
                        tb_error($sformatf("sample %0d: got %h expected %h", i, r.smp[i], w));
                        break;
                    end
                end
                // trigger rules need the record's position in the source stream: skipped
                // when the samples match several positions (e.g. a 1-sample record)
                if (ns > r.pre && r.unique_c) check_trigger(x, r);
                else if (ns > r.pre) n_ambiguous++;
            end
        endfunction
    endclass

    // ================================================================ environment
    class env;
        virtual axil_if axil_vif;
        virtual axis_if axis_vif;
        virtual pins_if pins;
        axil_master axil;
        axis_sink   sink;
        adc_monitor mon;
        ref_model   rm;
        adc_api     adc;
        int         depth_log2, depth;
        logic [31:0] shadow[64];
        int         n_complete = 0;     // completed records = expected next seq
        longint     last_ts = -1;
        int         n_records = 0, n_aborted = 0;
        longint     n_samples = 0;
        bit         k50_on = 1'b1;      // DUT parameter K_50OHM_ON (tb_top default)

        covergroup cfg_cg with function sample(acq_cfg c, int kind, bit aborted, bit full);
            option.per_instance = 1;
            cp_mode:  coverpoint c.decim_mode { bins m[] = {0, 1, 2}; }
            cp_avg:   coverpoint c.avg_log2 iff (c.decim_mode == DM_AVG) { bins n[] = {[0:10]}; }
            cp_fac:   coverpoint c.decim_factor iff (c.decim_mode != DM_AVG) {
                bins off = {[0:1]}; bins sml = {[2:8]}; bins mid = {[9:64]}; bins big = {[65:65535]}; }
            cp_src:   coverpoint c.trig_src { bins s[] = {0, 1, 2}; }
            cp_slope: coverpoint c.slope iff (c.trig_src == TS_LEVEL) { bins s[] = {0, 1, 2}; }
            cp_auto:  coverpoint c.auto_en;
            cp_hold:  coverpoint c.holdoff { bins zero = {0}; bins some = {[1:1000000]}; }
            cp_pre:   coverpoint c.pre_len {
                bins zero = {0}; bins sml = {[1:16]}; bins mid = {[17:1024]}; bins big = {[1025:1048576]}; }
            cp_post:  coverpoint c.post_len {
                bins one = {1}; bins sml = {[2:16]}; bins mid = {[17:1024]}; bins big = {[1025:1048576]}; }
            cp_full:  coverpoint full { bins full_depth = {1}; }
            cp_kind:  coverpoint kind { bins k[] = {[0:10]}; }
            cp_abort: coverpoint aborted;
            x_mode_src:  cross cp_mode, cp_src;
            x_mode_kind: cross cp_mode, cp_kind;
        endgroup

        function new(virtual axil_if a, virtual axis_if s, virtual pins_if p, int dl2, adc_api api);
            reg_info_t ri;
            axil_vif   = a;
            axis_vif   = s;
            pins       = p;
            depth_log2 = dl2;
            depth      = 1 << dl2;
            adc        = api;
            axil = new(a);
            mon  = new(p);
            sink = new(s, mon);
            rm   = new(mon);
            foreach (shadow[i]) shadow[i] = 0;
            for (int i = 0; i < NUM_REGS; i++) begin
                ri = reg_info(i);
                shadow[ri.addr >> 2] = ri.reset;
            end
            cfg_cg = new();
        endfunction

        task start();
            fork
                mon.run();
                sink.run();
            join_none
        endtask

        // ---------------------------------------------------------- register access
        task wr(input logic [7:0] a, input logic [31:0] d);
            shadow[a >> 2] = d;
            if (a == A_ADC_CTRL) mon.offset_bin = d[ADC_CTRL_OFFSET_BIN_LSB];
            axil.write(a, d);
        endtask
        task rd(input logic [7:0] a, output logic [31:0] d);
            axil.read(a, d);
        endtask
        function logic [31:0] sh(input logic [7:0] a); return shadow[a >> 2]; endfunction

        // CTRL pulse bits, keeping CONTINUOUS / OHSHIT_LOWZ_CLAMP as shadowed
        task ctrl_pulse(input logic [31:0] bits);
            wr(A_CTRL, (sh(A_CTRL) & (CTRL_CONTINUOUS_MASK | CTRL_OHSHIT_LOWZ_CLAMP_MASK)) | bits);
        endtask

        // poll until (reg & mask) == val; returns aclk cycles waited, -1 on timeout
        task poll(input logic [7:0] a, input logic [31:0] mask, input logic [31:0] val,
                  input longint max_cycles, output longint waited);
            logic [31:0] d;
            longint t0;
            t0 = pins.aclk_cyc;
            forever begin
                rd(a, d);
                if ((d & mask) == val) begin
                    waited = pins.aclk_cyc - t0;
                    return;
                end
                if (pins.aclk_cyc - t0 > max_cycles) begin
                    waited = -1;
                    return;
                end
            end
        endtask

        task wait_aclk(input int n);   repeat (n) @(posedge pins.aclk);    endtask
        task wait_adc(input longint n); repeat (n) @(posedge pins.adc_clk); endtask

        // ---------------------------------------------------------- bring-up
        // Short ADC wake (BFM wakes in 2 us), PDWN toggle so the wake timer reloads,
        // wait for ADC_READY. BFM: small noise so ADC data is unique (alignment).
        task init();
            longint w;
            adc.set_noise(0.8);
            adc.set_sine(0.6, 193.0e3, 0.0);
            wait (pins.aresetn === 1'b1);
            wait_aclk(20);
            wr(A_WAKE_CYCLES, 400);
            wr(A_ADC_CTRL, ADC_CTRL_PDWN_MASK | ADC_CTRL_OFFSET_BIN_MASK);
            wr(A_ADC_CTRL, ADC_CTRL_OFFSET_BIN_MASK);
            poll(A_STATUS, STATUS_ADC_READY_MASK, STATUS_ADC_READY_MASK, 5000, w);
            tb_check(w >= 0, "init: ADC_READY did not come up");
            wait_adc(200);
        endtask

        // ---------------------------------------------------------- config
        // Writes the acquisition and test-source registers of c (only those that differ
        // from the shadow); waits for the live config to reach adc_clk when it changed.
        task configure(input acq_cfg c);
            logic [31:0] v;
            bit live_changed;
            wr_if(A_DECIM, fld(c.decim_mode, DECIM_DECIM_MODE_LSB, DECIM_DECIM_MODE_MASK) |
                           fld(c.avg_log2, DECIM_AVG_COUNT_LOG2_LSB, DECIM_AVG_COUNT_LOG2_MASK) |
                           fld(c.decim_factor, DECIM_DECIM_FACTOR_LSB, DECIM_DECIM_FACTOR_MASK));
            wr_if(A_TRIG_CFG, fld(c.trig_src, TRIG_CFG_SOURCE_LSB, TRIG_CFG_SOURCE_MASK) |
                              fld(c.slope, TRIG_CFG_SLOPE_LSB, TRIG_CFG_SLOPE_MASK) |
                              fld(c.auto_en, TRIG_CFG_AUTO_LSB, TRIG_CFG_AUTO_MASK));
            wr_if(A_TRIG_LEVEL, fld(c.level, TRIG_LEVEL_LEVEL_Q15_LSB, TRIG_LEVEL_LEVEL_Q15_MASK) |
                                fld(c.hyst, TRIG_LEVEL_HYSTERESIS_Q15_LSB, TRIG_LEVEL_HYSTERESIS_Q15_MASK));
            wr_if(A_PRE_LEN, c.pre_len);
            wr_if(A_POST_LEN, c.post_len);
            wr_if(A_HOLDOFF, c.holdoff);
            wr_if(A_AUTO_TIMEOUT, c.auto_timeout);
            live_changed = 0;
            wr_chg(A_TEST_CTRL, fld(c.pattern, TEST_CTRL_PATTERN_SELECT_LSB, TEST_CTRL_PATTERN_SELECT_MASK), live_changed);
            if (is_dds(c.kind()))
                wr_chg(A_TEST_PHASE_INC, 32'(c.inc()), live_changed);
            wr_chg(A_TEST_P2P, fld(c.p2p, TEST_P2P_PEAK_TO_PEAK_CODES_LSB, TEST_P2P_PEAK_TO_PEAK_CODES_MASK), live_changed);
            wr_chg(A_TEST_DUTY, fld(c.duty, TEST_DUTY_HIGH_FRACTION_Q16_LSB, TEST_DUTY_HIGH_FRACTION_Q16_MASK), live_changed);
            wr_chg(A_TEST_AMPLITUDE, fld(c.amp, TEST_AMPLITUDE_PEAK_AMPLITUDE_CODES_LSB, TEST_AMPLITUDE_PEAK_AMPLITUDE_CODES_MASK), live_changed);
            wr_chg(A_TEST_DC, fld(c.offs, TEST_DC_OFFSET_CODES_LSB, TEST_DC_OFFSET_CODES_MASK) |
                              fld(c.cst, TEST_DC_CONSTANT_CODE_LSB, TEST_DC_CONSTANT_CODE_MASK), live_changed);
            if (live_changed) wait_aclk(200);
        endtask

        // write only when the value differs from the shadow; changed |= written
        task wr_if(input logic [7:0] a, input logic [31:0] d);
            bit ch;
            wr_chg(a, d, ch);
        endtask
        task wr_chg(input logic [7:0] a, input logic [31:0] d, inout bit changed);
            if (sh(a) !== d) begin
                changed = 1;
                wr(a, d);
            end
        endtask

        // expected AFE pin state: {K_ACCPL_N, k_50ohm (forced by the clamp), ATTEN, GAIN}
        task afe_pins(output bit [5:0] p);
            logic [31:0] es, a;
            rd(A_ERR_STATUS, es);
            a = sh(A_AFE);
            p = {a[AFE_K_ACCPL_N_LSB],
                 es[ERR_STATUS_LOWZ_CLAMP_LSB] ? k50_on : a[AFE_K_50OHM_LSB],
                 a[AFE_ATTEN_LSB +: 2], a[AFE_GAIN_LSB +: 2]};
        endtask

        task make_exp(input acq_cfg c, input int trig, output rec_exp x);
            x = new();
            x.cfg  = c.copy();
            x.kind = c.kind();
            x.seq  = n_complete;
            x.trig = trig;
            afe_pins(x.afe);
        endtask

        // ---------------------------------------------------------- records
        task get_record(input rec_exp x, output record r, input int timeout_us = 5000);
            r = null;
            fork : f_get
                sink.mb.get(r);
                #(real'(timeout_us) * 1000.0);
            join_any
            disable f_get;
            if (r == null) begin
                tb_error($sformatf("no record within %0d us", timeout_us));
                return;
            end
            check_record(r, x);
        endtask

        function void check_record(record r, rec_exp x);
            rm.check(r, x);
            n_records++;
            n_samples += r.smp.size();
            if (r.complete() && !r.aborted() && x.counts) n_complete++;
            if (r.aborted()) n_aborted++;
            if (last_ts >= 0 && r.ts <= last_ts)
                tb_error($sformatf("timestamp %0d not after the previous record's %0d", r.ts, last_ts));
            last_ts = r.ts;
            cfg_cg.sample(x.cfg, x.kind, r.aborted(), longint'(x.cfg.pre_len) + x.cfg.post_len == depth);
        endfunction

        function void report();
            $display("ENV: %0d records checked (%0d aborted), %0d samples; %0d tight trigger checks, %0d level-crossing checks, %0d trigger checks skipped (ambiguous position)",
                     n_records, n_aborted, n_samples, rm.n_tight_checked, rm.n_level_checked, rm.n_ambiguous);
            if (n_records > 0) begin
                $display("COVERAGE cfg_cg %0.1f%%: mode %0.0f avg %0.0f fac %0.0f src %0.0f slope %0.0f auto %0.0f hold %0.0f pre %0.0f post %0.0f full %0.0f kind %0.0f abort %0.0f mode x src %0.0f mode x kind %0.0f",
                    cfg_cg.get_inst_coverage(), cfg_cg.cp_mode.get_inst_coverage(),
                    cfg_cg.cp_avg.get_inst_coverage(), cfg_cg.cp_fac.get_inst_coverage(),
                    cfg_cg.cp_src.get_inst_coverage(), cfg_cg.cp_slope.get_inst_coverage(),
                    cfg_cg.cp_auto.get_inst_coverage(), cfg_cg.cp_hold.get_inst_coverage(),
                    cfg_cg.cp_pre.get_inst_coverage(), cfg_cg.cp_post.get_inst_coverage(),
                    cfg_cg.cp_full.get_inst_coverage(), cfg_cg.cp_kind.get_inst_coverage(),
                    cfg_cg.cp_abort.get_inst_coverage(), cfg_cg.x_mode_src.get_inst_coverage(),
                    cfg_cg.x_mode_kind.get_inst_coverage());
            end
        endfunction
    endclass

    `include "tests/test_base.sv"
    `include "test_list.svh"
endpackage
