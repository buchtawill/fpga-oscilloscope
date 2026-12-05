// tb_spi_master.sv: standalone self-checking testbench of the generic SPI master
// (../common/rtl/spi_master.sv), run by `make sim TB=tb_spi_master` (and make regress).
// Random frames: CPOL / CPHA (all four modes, changing between frames), 1..32 bits,
// half_period / cs_gap 0..5 (0 acts as 1), random request gaps (incl. back-to-back).
// A SPI slave model per mode shifts random data out on MISO and captures MOSI.
// Checks per frame: MOSI bits == s_data (MSB first), m_data == slave data, exact edge
// count; SCK at CPOL when CS falls and rises; edge e at e*H cycles after the CS fall,
// CS rise at (2N+1)*H; CS high exactly G cycles between back-to-back frames; m_valid
// once per frame, with CS rising; busy / s_ready consistent; SCK never changes with the
// CS fall (a CPOL change adds one half period before it).
`timescale 1ns / 1ps
module tb_spi_master;
    localparam int  MAX_BITS = 32;
    localparam real TCLK = 10.0;

    logic clk = 1'b0, rst = 1'b1;
    always #(TCLK / 2.0) clk = ~clk;

    logic                cpol, cpha, s_valid = 1'b0, s_ready, m_valid, busy, sclk, mosi, cs_n, miso = 1'b0;
    logic [7:0]          half_period, cs_gap;
    logic [MAX_BITS-1:0] s_data, m_data;
    logic [5:0]          s_nbits;

    spi_master #(.MAX_BITS(MAX_BITS), .DIV_W(8), .GAP_W(8)) dut (
        .clk, .rst, .cpol, .cpha, .half_period, .cs_gap, .s_valid, .s_ready, .s_data, .s_nbits,
        .m_valid, .m_data, .busy, .sclk, .mosi, .cs_n, .miso);

    int errors = 0, checks = 0, frames_done = 0;
    function automatic void chk(input bit c, input string msg);
        checks++;
        if (!c) begin
            errors++;
            if (errors < 40) $error("[%0t] %s", $realtime, msg);
        end
    endfunction

    typedef struct {
        bit cpol, cpha;
        int nb, h, g;
        logic [MAX_BITS-1:0] tx, slv;   // master data, slave data (right-aligned nb bits)
        bit b2b;                        // presented while the previous frame was in its gap
    } frm_t;
    frm_t exp_q[$];                     // requests accepted, in order
    frm_t cur;
    bit   have_cur = 0;

    // ---------------------------------------------------------------- driver
    int n_frames = 3000;
    initial begin
        int seed;
        if (!$value$plusargs("SEED=%d", seed)) seed = 1;
        $display("tb_spi_master: SEED=%0d", seed);
        cpol = 0; cpha = 0; half_period = 1; cs_gap = 1; s_data = 0; s_nbits = 1;
        repeat (5) @(posedge clk);
        rst <= 1'b0;
        repeat (3) @(posedge clk);
        for (int i = 0; i < n_frames; i++) begin
            frm_t f;
            automatic int gapc = ($urandom_range(3) == 0) ? $urandom_range(6) : 0;
            repeat (gapc) @(posedge clk);
            f.cpol = $urandom_range(1); f.cpha = $urandom_range(1);
            f.nb   = (i < 64) ? (i % 32) + 1 : $urandom_range(MAX_BITS, 1);
            f.h    = $urandom_range(5); f.g = $urandom_range(5);
            f.tx   = {$urandom()} & ((f.nb == 32) ? 32'hFFFF_FFFF : ((32'd1 << f.nb) - 1));
            f.slv  = {$urandom()} & ((f.nb == 32) ? 32'hFFFF_FFFF : ((32'd1 << f.nb) - 1));
            cpol <= f.cpol; cpha <= f.cpha; half_period <= f.h; cs_gap <= f.g;
            // bits above nb are don't care: random garbage there must not be sent
            s_data  <= (f.nb == 32) ? f.tx : (f.tx | ($urandom() << f.nb));
            s_nbits <= f.nb;
            s_valid <= 1'b1;
            // handshake sampled at the falling edge (no race with the DUT's rising-edge updates)
            begin
                bit acc;
                do begin
                    @(negedge clk);
                    acc   = (s_ready === 1'b1);
                    f.b2b = (dut.state == dut.S_GAP);   // accepted in the last GAP cycle
                    @(posedge clk);
                end while (!acc);
            end
            exp_q.push_back(f);
            s_valid <= 1'b0;
        end
        wait (frames_done == n_frames);
        repeat (20) @(posedge clk);
        chk(exp_q.size() == 0, $sformatf("%0d requests never completed", exp_q.size()));
        if (errors == 0) $display("PASS tb_spi_master frames=%0d checks=%0d", frames_done, checks);
        else             $display("FAIL tb_spi_master errors=%0d checks=%0d", errors, checks);
        $finish;
    end

    // ---------------------------------------------------------------- slave model + timing
    longint cyc = 0;
    always @(posedge clk) cyc <= cyc + 1;

    initial begin : slave
        static logic cs_q = 1'b1, sclk_q = 1'b0;
        logic [MAX_BITS-1:0] rx;
        int edges, out_idx, H, G;
        static longint t_fall = 0, t_rise = -1000;
        static bit prev_cpol = 0;          // SCK idles low after reset
        static int prev_g = 1;             // CS gap of the previous frame (it ends that frame)
        int hi;
        realtime tr;
        wait (rst === 1'b0);
        forever begin
            @(cs_n or sclk);
            #1ps;
            // ---- CS fall: frame start
            if (cs_q && !cs_n) begin
                chk(exp_q.size() > 0, "CS fell with no request");
                cur = exp_q.pop_front();
                have_cur = 1;
                H = (cur.h == 0) ? 1 : cur.h;
                G = (cur.g == 0) ? 1 : cur.g;
                t_fall = cyc;
                // a CPOL change moves SCK first and costs one half period (H) before the CS fall
                // the gap after a frame is that frame's cs_gap
                hi = prev_g + ((cur.cpol != prev_cpol) ? H : 0);
                if (cur.b2b)
                    chk(t_fall - t_rise == hi, $sformatf("CS high %0d cycles between back-to-back frames, expected %0d", t_fall - t_rise, hi));
                else
                    chk(t_fall - t_rise >= hi, $sformatf("CS high %0d cycles < %0d", t_fall - t_rise, hi));
                chk(sclk == cur.cpol, $sformatf("SCK %b at CS fall, CPOL %b", sclk, cur.cpol));
                chk(sclk == sclk_q, "SCK changed together with the CS fall");
                prev_cpol = cur.cpol;
                prev_g    = G;
                edges = 0; rx = '0; out_idx = cur.nb - 1;
                if (!cur.cpha) begin miso = cur.slv[out_idx]; out_idx--; end
            end
            // ---- SCK edge inside a frame
            if (!cs_n && have_cur && sclk !== sclk_q) begin
                bit leading;
                edges++;
                leading = (edges % 2) == 1;
                chk(cyc - t_fall == longint'(edges) * H,
                    $sformatf("edge %0d at %0d cycles after CS fall, expected %0d (H %0d)", edges, cyc - t_fall, edges * H, H));
                chk(sclk == (leading ? !cur.cpol : cur.cpol), $sformatf("edge %0d: SCK level %b (CPOL %b)", edges, sclk, cur.cpol));
                if (leading != cur.cpha) rx = {rx[MAX_BITS-2:0], mosi};        // sample edge
                else if (out_idx >= 0) begin miso = cur.slv[out_idx]; out_idx--; end  // shift edge
            end
            // ---- CS rise: frame end
            if (!cs_q && cs_n && have_cur) begin
                t_rise = cyc;
                chk(edges == 2 * cur.nb, $sformatf("%0d SCK edges for %0d bits", edges, cur.nb));
                chk(t_rise - t_fall == longint'(2 * cur.nb + 1) * H,
                    $sformatf("CS low %0d cycles, expected %0d", t_rise - t_fall, (2 * cur.nb + 1) * H));
                chk(sclk == cur.cpol, "SCK not at CPOL when CS rises");
                chk(rx == cur.tx, $sformatf("mode %0d%0d nb %0d: slave got %h, sent %h", cur.cpol, cur.cpha, cur.nb, rx, cur.tx));
                @(negedge clk);
                chk(m_valid === 1'b1, "m_valid not with CS rise");
                chk(m_data == cur.slv, $sformatf("mode %0d%0d nb %0d: m_data %h, slave sent %h", cur.cpol, cur.cpha, cur.nb, m_data, cur.slv));
                have_cur = 0;
                frames_done++;
            end
            cs_q = cs_n; sclk_q = sclk;
        end
    end

    // m_valid only with a CS rise; busy whenever CS is low
    int n_mvalid = 0;
    always @(posedge clk) if (!rst) begin
        if (m_valid) n_mvalid++;
        if (!cs_n) chk(busy, "CS low while not busy");
    end
    final chk(n_mvalid == frames_done, $sformatf("m_valid %0d times for %0d frames", n_mvalid, frames_done));
endmodule
