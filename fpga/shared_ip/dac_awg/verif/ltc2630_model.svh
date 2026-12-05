// ltc2630_model.svh: behavioural model of the LTC2630A-LZ12 (U5) on the SPI pins,
// included into tb_pkg. Built from docs/ltc2630fg_dac.pdf (checked 2026-12-05):
//   - CS/LD low enables SCK; SDI shifted in on SCK rising edges; the command executes
//     at the CS/LD rising edge. Word = 24 bits {C3..C0, 4 x, D11..D0, 4 x} or 32 bits
//     (8 leading don't-care bits); the last 24 bits count. Anything else: error here
//     (the core must always send 24).
//   - Commands: 0000 write input reg, 0001 update (power up), 0011 write + update
//     (power up), 0100 power down, 0110 internal reference, 0111 VCC reference;
//     others reserved (error).
//   - Power-on (Z option): input = DAC register = 0 (zero scale), internal 2.5 V reference.
//   - Timing (VFS = 2.5 V table, minimums): t1 SDI setup 4, t2 SDI hold 4, t3 SCK high 9,
//     t4 SCK low 9, t5 CS/LD high pulse 10, t6 SCK rise to CS/LD rise 7, t7 CS/LD fall to
//     SCK rise 7, t10 CS/LD rise to SCK rise 7 (ns); SCK <= 50 MHz (period >= 20 ns).
// Every violation is a tb_error. Each executed word is logged (frames queue).
class ltc2630_model;
    // datasheet minimums, ns
    localparam real T1 = 4.0, T2 = 4.0, T3 = 9.0, T4 = 9.0, T5 = 10.0, T6 = 7.0, T7 = 7.0,
                    T10 = 7.0, TSCK = 20.0;
    localparam real VCC = 3.3;          // DAC_VDD (+3V3A) on the board

    typedef struct {
        realtime     t;                 // CS/LD rise
        longint      cyc;               // aclk cycle of the CS/LD rise
        int          nbits;
        logic [3:0]  cmd;
        logic [11:0] code;
        real         min_sck_period;    // shortest SCK period in the word (ns)
        real         min_high, min_low; // shortest SCK high / low time (ns)
    } frame_t;

    virtual pins_if vif;
    frame_t   frames[$];
    // device state
    logic [11:0] input_reg = '0;
    logic [11:0] dac_reg   = '0;
    bit          pdown     = 0;
    bit          ref_vcc   = 0;
    int          n_violations = 0;

    // shift / timing state
    local logic [31:0] sh;
    local int          nbits;
    local realtime     t_cs_fall = -1.0e9, t_cs_rise = -1.0e9, t_rise = -1.0e9, t_fall = -1.0e9, t_sdi = -1.0e9;
    local real         min_per, min_hi, min_lo;
    local logic        cs_q = 1'b1, sck_q = 1'b0, sdi_q = 1'b0;

    function new(virtual pins_if v);
        vif = v;
    endfunction

    function void viol(input string msg);
        n_violations++;
        tb_error($sformatf("LTC2630 timing: %s", msg));
    endfunction

    // DAC output voltage (unloaded)
    function real vout();
        if (pdown) return 0.0;
        return real'(dac_reg) / 4096.0 * (ref_vcc ? VCC : 2.5);
    endfunction

    task run();
        logic cs, sck, sdi;
        realtime t;
        forever begin
            @(vif.dac_cs_n or vif.dac_sck or vif.dac_sdi);
            t = $realtime;
            #1ps;                       // let every same-time NBA update settle
            cs = vif.dac_cs_n; sck = vif.dac_sck; sdi = vif.dac_sdi;
            if ($isunknown({cs, sck, sdi})) begin
                if (vif.aresetn === 1'b1) tb_error($sformatf("LTC2630 pins X: cs %b sck %b sdi %b", cs, sck, sdi));
                cs_q = cs; sck_q = sck; sdi_q = sdi;
                continue;
            end
            // ---- CS/LD fall
            if (cs_q && !cs) begin
                if (t - t_cs_rise < T5) viol($sformatf("t5 CS/LD high %0.2f ns < %0.1f", t - t_cs_rise, T5));
                t_cs_fall = t;
                nbits = 0; sh = '0;
                min_per = 1.0e9; min_hi = 1.0e9; min_lo = 1.0e9;
            end
            // ---- SDI change (hold vs the previous rising edge inside the word)
            if (sdi !== sdi_q) begin
                if (!cs && nbits > 0 && (t - t_rise) < T2)
                    viol($sformatf("t2 SDI hold %0.2f ns < %0.1f (bit %0d)", t - t_rise, T2, nbits));
                t_sdi = t;
            end
            // ---- SCK rise
            if (!sck_q && sck) begin
                if (!cs) begin
                    if (t - t_sdi < T1)     viol($sformatf("t1 SDI setup %0.2f ns < %0.1f (bit %0d)", t - t_sdi, T1, nbits));
                    if (t - t_cs_fall < T7) viol($sformatf("t7 CS/LD fall to SCK rise %0.2f ns < %0.1f", t - t_cs_fall, T7));
                    if (nbits > 0) begin
                        if (t - t_rise < TSCK) viol($sformatf("SCK period %0.2f ns < %0.1f (50 MHz)", t - t_rise, TSCK));
                        if (t - t_rise < min_per) min_per = t - t_rise;
                    end
                    if (t_fall > t_cs_fall) begin
                        if (t - t_fall < T4) viol($sformatf("t4 SCK low %0.2f ns < %0.1f", t - t_fall, T4));
                        if (t - t_fall < min_lo) min_lo = t - t_fall;
                    end
                    sh = {sh[30:0], sdi};
                    nbits++;
                end else begin
                    if (t - t_cs_rise < T10) viol($sformatf("t10 CS/LD rise to SCK rise %0.2f ns < %0.1f", t - t_cs_rise, T10));
                end
                t_rise = t;
            end
            // ---- SCK fall
            if (sck_q && !sck) begin
                if (!cs && t_rise > t_cs_fall) begin
                    if (t - t_rise < T3) viol($sformatf("t3 SCK high %0.2f ns < %0.1f", t - t_rise, T3));
                    if (t - t_rise < min_hi) min_hi = t - t_rise;
                end
                t_fall = t;
            end
            // ---- CS/LD rise: execute
            if (!cs_q && cs) begin
                if (nbits > 0 && t - t_rise < T6) viol($sformatf("t6 SCK rise to CS/LD rise %0.2f ns < %0.1f", t - t_rise, T6));
                t_cs_rise = t;
                execute(t);
            end
            cs_q = cs; sck_q = sck; sdi_q = sdi;
        end
    endtask

    local function void execute(input realtime t);
        frame_t f;
        logic [23:0] w;
        f.t = t; f.cyc = vif.cyc; f.nbits = nbits;
        f.min_sck_period = min_per; f.min_high = min_hi; f.min_low = min_lo;
        w = sh[23:0];
        f.cmd  = w[23:20];
        f.code = w[15:4];
        frames.push_back(f);
        if (nbits != 24) begin
            tb_error($sformatf("LTC2630: word of %0d bits (the core must send 24)", nbits));
            if (nbits != 32) return;   // the part ignores other lengths' meaning: not modelled
        end
        case (f.cmd)
            4'b0000: input_reg = f.code;
            4'b0001: begin dac_reg = input_reg; pdown = 0; end
            4'b0011: begin input_reg = f.code; dac_reg = f.code; pdown = 0; end
            4'b0100: pdown = 1;
            4'b0110: ref_vcc = 0;
            4'b0111: ref_vcc = 1;
            default: tb_error($sformatf("LTC2630: reserved command %b", f.cmd));
        endcase
    endfunction
endclass
