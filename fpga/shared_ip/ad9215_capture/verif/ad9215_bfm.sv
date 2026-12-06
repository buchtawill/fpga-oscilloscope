// ad9215_bfm.sv: behavioral model of the Analog Devices AD9215BRUZ-65 ADC
// (10-bit, 65 MSPS, pipelined, parallel CMOS outputs + OR) for testbenches of
// ad9215_capture. Simulation only, no vendor primitives. Tested with xsim 2024.1.
//
// ---------------------------------------------------------------------------
// Datasheet numbers modelled (docs/ad9215.pdf, Rev. B, -65 grade)
// ---------------------------------------------------------------------------
//   Conversion rate      5 .. 65 MSPS (-80: 80, -105: 105; set FMAX_MSPS)
//   Pipeline latency     5 clock cycles                       (LATENCY)
//   Output delay tOD     2.5 min / 4.8 typ / 6.5 max ns from CLK rise
//   Aperture delay tA    2.4 ns: input is sampled 2.4 ns after CLK rise
//   Aperture jitter      0.5 ps rms (JITTER_PS_RMS, default 0 = off)
//   Wake-up from PDWN    ~7 ms with 0.1 uF + 10 uF on REFT/REFB (WAKE_TIME_NS)
//   Out-of-range recov.  1 cycle (not modelled: recovery is ideal)
//   PDWN                 active high; standby => D[9:0] and OR are high-Z
//   Coding (Table 8)     span 2 V p-p (VREF = 1 V) or 1 V p-p (VREF = 0.5 V)
//                        offset binary: 0 = -FS, 512 = 0 V, 1023 = +FS - 1 LSB
//                        two's complement = offset binary with D9 inverted
//   MODE (Table 9)       AGND: offset bin, DCS off | 1/3 AVDD: offset bin, DCS on
//                        2/3 AVDD: 2's comp, DCS on | AVDD: 2's comp, DCS off
//                        Board strap is 1/3 AVDD => TWOS_COMP = 0 (default).
//                        DCS is not modelled (no duty-cycle effects).
//
// Transfer function (LSB = span/1024, ideal, plus optional errors):
//   x    = vin * (1 + gain_pct/100) / LSB + offset_lsb + N(0, noise_lsb_rms)
//   raw  = floor(x + 0.5) + 512          (transitions at +/-0.5 LSB, per the
//                                          datasheet gain/offset definitions)
//   OR   = (raw < 0) || (raw > 1023);  code = clamp(raw, 0, 1023)
//   So OR asserts for vin <  -FS - 0.5 LSB  (code 0)
//                 or  vin >= +FS - 0.5 LSB  (code 1023).
//   OR is aligned with its data word; OR & D9 tells which side (offset bin:
//   D9=1 high, D9=0 low; two's complement: inverted).
//
// ---------------------------------------------------------------------------
// Pin timing
// ---------------------------------------------------------------------------
//   Sample N is taken at CLK rise N + tA. Its word appears on D/OR after
//   CLK rise N+LATENCY: the previous word holds until tOD_min, the new word
//   is stable from tOD_max (or the chosen delay) until the next tOD_min.
//   tod_mode (runtime, set_tod_mode()):
//     TOD_XWIN   (0, default) D/OR = X from tOD_min to tOD_max after every
//                edge (even if the word does not change). Capturing in that
//                window gives X, so capture-timing bugs are visible.
//     TOD_FIXED  (1) new word at exactly tOD_typ.
//     TOD_RANDOM (2) new word at a uniform random delay in [tOD_min, tOD_max]
//                per edge (same delay for all bits), seeded.
//
// Power-down / wake:
//   pdwn !== 0 (1, X or Z: the board has a pull-up)  => standby, D/OR = 'z,
//   pipeline flushed, pending outputs cancelled. When pdwn goes 0 (also at
//   time 0), the part wakes for WAKE_TIME_NS; samples taken before wake-up
//   completes are invalid, so outputs are X (or random garbage if
//   wake_garbage = 1) until the first valid sample has gone through the
//   pipeline. Wake time is fixed (the real part wakes faster after short
//   standby). Override WAKE_TIME_NS in sims (e.g. 2000).
//
// Clock checks: rising-edge period outside [1/FMAX_MSPS, 1/FMIN_MSPS] (0.5%
//   tolerance) gives $warning (first 10 printed) and increments
//   clk_warn_count. Checks run only while pdwn = 0; the first edge after a
//   pdwn change is not checked.
//
// ---------------------------------------------------------------------------
// Usage
// ---------------------------------------------------------------------------
//   ad9215_bfm #(.WAKE_TIME_NS(2000)) adc (
//       .clk(adc_clk), .pdwn(adc_pdwn), .ain(ain_v), .d(adc_d), .or_o(adc_or));
//
//   Analog source (runtime; all voltages are differential VIN+ - VIN-, any
//   value allowed, so the input can exceed full scale to exercise OR):
//     adc.use_ext();                         sample the `ain` real port (default)
//     adc.set_dc(v);
//     adc.set_sine    (amp_v, freq_hz, offset_v = 0, phase_deg = 0);
//     adc.set_square  (amp_v, freq_hz, offset_v = 0, phase_deg = 0);
//     adc.set_triangle(amp_v, freq_hz, offset_v = 0, phase_deg = 0); // starts at -amp
//     adc.set_ramp    (amp_v, freq_hz, offset_v = 0, phase_deg = 0); // sawtooth -amp..+amp
//     adc.push_analog(v); adc.use_queue();   one queued value per conversion;
//                                            holds the last value when empty
//     adc.analog_at(t_ns)                    built-in generator value at time t
//   Generators use absolute sim time (phase 0 at t = 0). Arbitrary waveforms:
//   drive `ain` from the TB (it is sampled at CLK rise + tA), or use the queue.
//
//   Configuration (runtime; parameters give the defaults):
//     adc.set_format(twos);                  0 offset binary, 1 two's complement
//     adc.set_span(vpp);                     2.0 or 1.0 (1..2 allowed)
//     adc.set_tod_mode(mode);                TOD_XWIN / TOD_FIXED / TOD_RANDOM
//     adc.set_errors(gain_pct, offset_lsb, noise_lsb_rms);
//     adc.set_jitter(ps_rms);                aperture jitter, built-in sources only
//     adc.set_seed(seed);                    reseeds noise/jitter and timing RNGs
//     adc.wake_garbage = 1;                  random codes instead of X while waking
//   Format, span and errors apply at sample time.
//
//   Expected stream / scoreboard: every VALID word is recorded at the moment
//   it becomes stable on the pins (X / garbage / flushed words are not).
//     n = adc.sb_count();
//     ok = adc.get_expected(d, ovr, v, t_sample, t_valid);   pops oldest, 0 if empty
//     adc.sb_clear();   adc.sb_enable = 0;   adc.sb_dropped (overflow count)
//   d/ovr are exactly what the pins show (format applied). t_sample is the
//   time the analog input was sampled, t_valid when the word became stable.
//   A capture TB pops one record per captured word (or skips records whose
//   t_valid predates the capture start). Depth is capped at SB_MAX_DEPTH
//   (oldest dropped). adc.ideal_code(v, d, ovr) converts a voltage with the
//   current settings but without noise.
//   Counters: adc.n_samples (valid conversions), adc.clk_warn_count.
// ---------------------------------------------------------------------------
`timescale 1ns / 1ps
module ad9215_bfm #(
    parameter bit  TWOS_COMP     = 1'b0,    // board: MODE = 1/3 AVDD => offset binary
    parameter real SPAN_VPP      = 2.0,     // 2.0 (VREF = 1 V) or 1.0 (VREF = 0.5 V)
    parameter int  LATENCY       = 5,       // clock cycles
    parameter real TOD_MIN_NS    = 2.5,
    parameter real TOD_TYP_NS    = 4.8,
    parameter real TOD_MAX_NS    = 6.5,
    parameter int  TOD_MODE      = 0,       // 0 X window, 1 fixed typ, 2 random
    parameter real T_APERTURE_NS = 2.4,
    parameter real JITTER_PS_RMS = 0.0,     // datasheet 0.5
    parameter real WAKE_TIME_NS  = 7.0e6,   // 7 ms
    parameter bit  WAKE_GARBAGE  = 1'b0,
    parameter real FMIN_MSPS     = 5.0,
    parameter real FMAX_MSPS     = 65.0,    // 80 / 105 for the faster grades
    parameter real GAIN_ERR_PCT  = 0.0,
    parameter real OFFSET_LSB    = 0.0,
    parameter real NOISE_LSB_RMS = 0.0,
    parameter int  SEED          = 1,
    parameter int  SB_MAX_DEPTH  = 1 << 20
) (
    input  wire       clk,
    input  wire       pdwn,     // active high, standby => outputs high-Z
    input  real       ain,      // external differential input (V), used by use_ext()
    output wire [9:0] d,
    output wire       or_o
);
    // ------------------------------------------------------------- constants
    localparam int TOD_XWIN = 0, TOD_FIXED = 1, TOD_RANDOM = 2;
    localparam int SRC_EXT = 0, SRC_DC = 1, SRC_SINE = 2, SRC_SQUARE = 3,
                   SRC_TRI = 4, SRC_RAMP = 5, SRC_QUEUE = 6;
    localparam real PI = 3.14159265358979323846;

    // ------------------------------------------------------- runtime config
    bit  twos_comp     = TWOS_COMP;
    real span_vpp      = SPAN_VPP;
    int  tod_mode      = TOD_MODE;
    real gain_err_pct  = GAIN_ERR_PCT;
    real offset_lsb    = OFFSET_LSB;
    real noise_lsb_rms = NOISE_LSB_RMS;
    real jitter_ps_rms = JITTER_PS_RMS;
    bit  wake_garbage  = WAKE_GARBAGE;
    bit  sb_enable     = 1'b1;

    int  src = SRC_EXT;
    real g_amp = 0.0, g_freq = 0.0, g_off = 0.0, g_phase = 0.0;
    real aq[$];
    real aq_last = 0.0;
    bit  aq_warned = 0;

    // ------------------------------------------------------------- state
    typedef struct {
        bit        valid;
        realtime   t_sample;
        real       v;
        logic [9:0] d;
        logic      ovr;
    } word_t;

    typedef struct {
        realtime    t_sample;
        realtime    t_valid;
        real        v;
        logic [9:0] d;
        logic       ovr;
    } sb_rec_t;

    word_t   pipe[$];
    sb_rec_t sb_q[$];
    longint  sb_dropped     = 0;
    longint  n_samples      = 0;
    int      clk_warn_count = 0;

    bit      standby  = 1'b1;
    realtime wake_end = 0;
    realtime last_edge = -1;
    integer  rng_n;                 // noise / jitter
    integer  rng_t;                 // tOD random / garbage

    logic [9:0] d_drv  = 'z;
    logic       or_drv = 1'bz;
    assign d    = d_drv;
    assign or_o = or_drv;

    initial begin
        rng_n = SEED;
        rng_t = SEED ^ 32'h5A5A_1234;
    end

    // ------------------------------------------------------------- RNG helpers
    function automatic real urand_n();
        return ($unsigned($random(rng_n)) + 0.5) / 4294967296.0;
    endfunction
    function automatic real urand_t();
        return ($unsigned($random(rng_t)) + 0.5) / 4294967296.0;
    endfunction
    function automatic real gauss_n();   // Box-Muller, N(0,1)
        real u1, u2;
        u1 = urand_n();
        u2 = urand_n();
        return $sqrt(-2.0 * $ln(u1)) * $cos(2.0 * PI * u2);
    endfunction

    // ------------------------------------------------------------- config API
    task automatic set_format(input bit twos);   twos_comp = twos; endtask
    task automatic set_span(input real vpp);
        if (vpp < 1.0 || vpp > 2.0)
            $warning("ad9215_bfm: span %f V p-p outside the 1..2 V range", vpp);
        span_vpp = vpp;
    endtask
    task automatic set_tod_mode(input int mode); tod_mode = mode; endtask
    task automatic set_errors(input real gain_pct, input real off_lsb, input real noise_rms);
        gain_err_pct = gain_pct; offset_lsb = off_lsb; noise_lsb_rms = noise_rms;
    endtask
    task automatic set_jitter(input real ps_rms); jitter_ps_rms = ps_rms; endtask
    task automatic set_seed(input int s);
        rng_n = s;
        rng_t = s ^ 32'h5A5A_1234;
    endtask

    // ------------------------------------------------------------- analog API
    task automatic use_ext();   src = SRC_EXT;   endtask
    task automatic use_queue(); src = SRC_QUEUE; aq_warned = 0; endtask
    task automatic push_analog(input real v); aq.push_back(v); endtask
    task automatic set_dc(input real v);
        src = SRC_DC; g_off = v; g_amp = 0.0;
    endtask
    task automatic set_gen(input int kind, input real amp, input real freq,
                           input real offs, input real phase_deg);
        src = kind; g_amp = amp; g_freq = freq; g_off = offs; g_phase = phase_deg;
    endtask
    task automatic set_sine(input real amp_v, input real freq_hz,
                            input real offset_v = 0.0, input real phase_deg = 0.0);
        set_gen(SRC_SINE, amp_v, freq_hz, offset_v, phase_deg);
    endtask
    task automatic set_square(input real amp_v, input real freq_hz,
                              input real offset_v = 0.0, input real phase_deg = 0.0);
        set_gen(SRC_SQUARE, amp_v, freq_hz, offset_v, phase_deg);
    endtask
    task automatic set_triangle(input real amp_v, input real freq_hz,
                                input real offset_v = 0.0, input real phase_deg = 0.0);
        set_gen(SRC_TRI, amp_v, freq_hz, offset_v, phase_deg);
    endtask
    task automatic set_ramp(input real amp_v, input real freq_hz,
                            input real offset_v = 0.0, input real phase_deg = 0.0);
        set_gen(SRC_RAMP, amp_v, freq_hz, offset_v, phase_deg);
    endtask

    // Built-in generator value at time t (ns). EXT/QUEUE sources return 0.
    function automatic real analog_at(input real t_ns);
        real ph;
        ph = g_freq * t_ns * 1.0e-9 + g_phase / 360.0;
        ph = ph - $floor(ph);
        case (src)
            SRC_DC:     return g_off;
            SRC_SINE:   return g_off + g_amp * $sin(2.0 * PI * ph);
            SRC_SQUARE: return g_off + ((ph < 0.5) ? g_amp : -g_amp);
            SRC_TRI:    return g_off + g_amp * ((ph < 0.5) ? (4.0 * ph - 1.0) : (3.0 - 4.0 * ph));
            SRC_RAMP:   return g_off + g_amp * (2.0 * ph - 1.0);
            default:    return 0.0;
        endcase
    endfunction

    // ------------------------------------------------------------- conversion
    // Ideal (noise-free) conversion with current format/span/gain/offset.
    function automatic void ideal_code(input real v, output logic [9:0] dout, output logic ovr);
        convert(v, 1'b0, dout, ovr);
    endfunction

    function automatic void convert(input real v, input bit noisy,
                                    output logic [9:0] dout, output logic ovr);
        real lsb, x;
        longint raw;
        lsb = span_vpp / 1024.0;
        x = v * (1.0 + gain_err_pct / 100.0) / lsb + offset_lsb;
        if (noisy && noise_lsb_rms > 0.0) x = x + noise_lsb_rms * gauss_n();
        if (x >  1.0e6) x =  1.0e6;   // keep the integer conversion sane
        if (x < -1.0e6) x = -1.0e6;
        raw = longint'($floor(x + 0.5)) + 512;
        ovr = (raw < 0) || (raw > 1023);
        if (raw < 0)    raw = 0;
        if (raw > 1023) raw = 1023;
        dout = raw[9:0];
        if (twos_comp) dout[9] = ~dout[9];
    endfunction

    function automatic real sample_input(input realtime t_ns);
        real tj;
        case (src)
            SRC_EXT: return ain;
            SRC_QUEUE: begin
                if (aq.size() > 0) aq_last = aq.pop_front();
                else if (!aq_warned) begin
                    aq_warned = 1;
                    $warning("ad9215_bfm: analog queue empty at %t, holding %f V", $realtime, aq_last);
                end
                return aq_last;
            end
            default: begin
                tj = t_ns;
                if (jitter_ps_rms > 0.0) tj = tj + jitter_ps_rms * 1.0e-3 * gauss_n();
                return analog_at(tj);
            end
        endcase
    endfunction

    // ------------------------------------------------------------- scoreboard
    function automatic int sb_count(); return sb_q.size(); endfunction
    function automatic void sb_clear(); sb_q.delete(); endfunction
    function automatic bit get_expected(output logic [9:0] dout, output logic ovr,
                                        output real v, output realtime t_sample,
                                        output realtime t_valid);
        sb_rec_t r;
        if (sb_q.size() == 0) return 1'b0;
        r = sb_q.pop_front();
        dout = r.d; ovr = r.ovr; v = r.v; t_sample = r.t_sample; t_valid = r.t_valid;
        return 1'b1;
    endfunction

    // ------------------------------------------------------------- scheduling
    // Each CLK rise gets a sequence number. The sample (edge + tA), the X window
    // start (edge + tOD_min) and the new word (edge + tOD) are scheduled as
    // delayed nonblocking writes of that number to a "tick" variable, with the
    // payload in a queue. (No fork/join_none per edge: xsim never frees those
    // processes, which grows memory by ~5 KB per sample.) pdwn flushes the
    // queues, so ticks still in flight find no matching entry and do nothing.
    typedef struct {
        int      seq;
        realtime t_edge;
        word_t   w;
    } ev_t;

    ev_t samp_q[$], x_q[$], out_q[$];
    int  seq = 0;
    int  samp_tick = 0, x_tick = 0, out_tick = 0;

    task automatic flush_events();
        samp_q.delete(); x_q.delete(); out_q.delete();
    endtask

    // ------------------------------------------------------------- power-down
    task automatic apply_pdwn();
        pipe.delete();
        flush_events();
        last_edge = -1;
        if (pdwn === 1'b0) begin
            standby  = 1'b0;
            wake_end = $realtime + WAKE_TIME_NS;
            d_drv  = 'x;
            or_drv = 1'bx;
        end else begin
            standby = 1'b1;
            d_drv  = 'z;
            or_drv = 1'bz;
        end
    endtask

    initial begin
        #0 apply_pdwn();
    end
    always @(pdwn) apply_pdwn();

    // ------------------------------------------------------------- clock checks
    task automatic clock_check(input realtime t);
        real per, pmin, pmax;
        if (last_edge >= 0) begin
            per  = t - last_edge;
            pmin = 1000.0 / FMAX_MSPS * 0.995;
            pmax = 1000.0 / FMIN_MSPS * 1.005;
            if (per < pmin || per > pmax) begin
                clk_warn_count++;
                if (clk_warn_count <= 10)
                    $warning("ad9215_bfm: CLK period %0.3f ns (%0.2f MSPS) outside %0.1f..%0.1f MSPS at %t",
                             per, 1000.0 / per, FMIN_MSPS, FMAX_MSPS, $realtime);
            end
        end
        last_edge = t;
    endtask

    // ------------------------------------------------------------- CLK rise
    always @(posedge clk) begin
        if (clk === 1'b1 && !standby) begin
            ev_t e;
            real dly;
            seq++;
            clock_check($realtime);
            e.seq    = seq;
            e.t_edge = $realtime;
            // output stage: word sampled LATENCY edges ago
            if (pipe.size() >= LATENCY) e.w = pipe.pop_front();
            else                        e.w.valid = 1'b0;
            case (tod_mode)
                TOD_FIXED:  dly = TOD_TYP_NS;
                TOD_RANDOM: dly = TOD_MIN_NS + urand_t() * (TOD_MAX_NS - TOD_MIN_NS);
                default:    dly = TOD_MAX_NS;
            endcase
            if (tod_mode == TOD_XWIN) begin
                x_q.push_back(e);
                x_tick <= #(TOD_MIN_NS) seq;
            end
            out_q.push_back(e);
            out_tick <= #(dly) seq;
            // input stage
            samp_q.push_back(e);
            samp_tick <= #(T_APERTURE_NS) seq;
        end
    end

    // ------------------------------------------------------------- sample (edge + tA)
    always @(samp_tick) begin
        ev_t   e;
        word_t w;
        while (samp_q.size() > 0 && samp_q[0].seq < samp_tick) void'(samp_q.pop_front());
        if (samp_q.size() > 0 && samp_q[0].seq == samp_tick) begin
            e = samp_q.pop_front();
            w.t_sample = e.t_edge + T_APERTURE_NS;
            w.v        = sample_input(w.t_sample);
            w.valid    = (w.t_sample >= wake_end);
            convert(w.v, 1'b1, w.d, w.ovr);
            if (w.valid) n_samples++;
            pipe.push_back(w);
        end
    end

    // ------------------------------------------------------------- X window (edge + tOD_min)
    always @(x_tick) begin
        while (x_q.size() > 0 && x_q[0].seq < x_tick) void'(x_q.pop_front());
        if (x_q.size() > 0 && x_q[0].seq == x_tick) begin
            void'(x_q.pop_front());
            d_drv  = 'x;
            or_drv = 1'bx;
        end
    end

    // ------------------------------------------------------------- new word (edge + tOD)
    always @(out_tick) begin
        ev_t     e;
        sb_rec_t r;
        while (out_q.size() > 0 && out_q[0].seq < out_tick) void'(out_q.pop_front());
        if (out_q.size() > 0 && out_q[0].seq == out_tick) begin
            e = out_q.pop_front();
            if (e.w.valid) begin
                d_drv  = e.w.d;
                or_drv = e.w.ovr;
                if (sb_enable) begin
                    r.t_sample = e.w.t_sample; r.t_valid = $realtime;
                    r.v = e.w.v; r.d = e.w.d; r.ovr = e.w.ovr;
                    sb_q.push_back(r);
                    if (sb_q.size() > SB_MAX_DEPTH) begin
                        void'(sb_q.pop_front());
                        sb_dropped++;
                    end
                end
            end else if (wake_garbage) begin
                d_drv  = $random(rng_t);
                or_drv = $random(rng_t);
            end else begin
                d_drv  = 'x;
                or_drv = 1'bx;
            end
        end
    end
endmodule
