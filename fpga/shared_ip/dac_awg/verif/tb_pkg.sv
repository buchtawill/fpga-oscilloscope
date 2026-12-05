// tb_pkg.sv: class library of the dac_awg testbench (tb_top).
//   axil_master    AXI4-Lite write / read (random channel delays, serialized)
//   axis_src       AXIS source: words from a queue, random TVALID gaps (valid %), log of
//                  every accepted word
//   ltc2630_model  the DAC on the SPI pins: datasheet timing checks, command decode,
//                  log of executed words (ltc2630_model.svh)
//   env            builds / connects everything; register helpers; reference model of
//                  the sample formula, the pacer and the DDS; sync monitor
//   test_base + tests/test_*.sv (included at the end), create_test() from test_list.svh
// Errors: tb_error() counts into g_errors (also used by the SVA in tb_sva.sv).
`timescale 1ns / 1ps
package tb_pkg;
    timeunit 1ns;
    timeprecision 1ps;
    import dac_awg_tb_regs_pkg::*;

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
    localparam int SRC_DC = 0, SRC_DDS = 1, SRC_STREAM = 2;
    localparam logic [3:0] CMD_WU = 4'b0011, CMD_PD = 4'b0100, CMD_REF_INT = 4'b0110, CMD_REF_VCC = 4'b0111;
    localparam int WORD_BITS = 24;
    localparam real ACLK_NS = 11.428;   // 87.504375 MHz (tb_top)

    function automatic logic [31:0] fld(input longint v, input int lsb, input logic [31:0] mask);
        return (32'(v) << lsb) & mask;
    endfunction
    function automatic longint fget(input logic [31:0] r, input int lsb, input logic [31:0] mask);
        return (r & mask) >> lsb;
    endfunction

    // reference sample formula (rdl/dac_awg.rdl): code = sat12(OFFSET + floor((s*G + 2^16) / 2^17))
    // computed independently of the RTL: real-valued product, floor(), saturation
    function automatic int ref_code(input int s_q15, input int gain_q13, input int offset, output bit clip);
        longint p, q;
        p = longint'(s_q15) * longint'(gain_q13) + 65536;
        q = (p >= 0) ? (p / 131072) : -((-p + 131071) / 131072);     // floor division
        q += offset;
        clip = (q < 0) || (q > 4095);
        if (q < 0) q = 0;
        if (q > 4095) q = 4095;
        return int'(q);
    endfunction
    function automatic int sx16(input logic [15:0] v); return int'($signed(v)); endfunction
    function automatic int sx18(input logic [17:0] v); return int'($signed(v)); endfunction

    // ================================================================ AXI4-Lite master
    class axil_master;
        virtual axil_if vif;
        semaphore       lock;
        int             max_delay = 2;

        function new(virtual axil_if v);
            vif  = v;
            lock = new(1);
        endfunction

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

    // ================================================================ AXIS source
    class axis_src;
        virtual axis_if vif;
        logic [15:0] q[$];              // words to send
        logic [15:0] sent[$];           // words accepted by the DUT, in order
        int          valid_pct = 100;   // chance per cycle that TVALID is offered (when q not empty)

        function new(virtual axis_if v);
            vif = v;
        endfunction

        // the handshake is sampled at the falling edge (TREADY comes from DUT flops),
        // so there is no race with the DUT's own updates at the rising edge
        task run();
            bit hs;
            forever begin
                @(negedge vif.clk);
                hs = vif.tvalid && vif.tready;
                @(posedge vif.clk);
                if (hs) begin
                    sent.push_back(vif.tdata);
                    void'(q.pop_front());
                end
                // offer the head word (TVALID may only drop after a transfer)
                if (vif.tvalid && !hs) continue;
                if (q.size() > 0 && $urandom_range(99) < valid_pct) begin
                    vif.tdata  <= q[0];
                    vif.tvalid <= 1'b1;
                end else begin
                    vif.tvalid <= 1'b0;
                    vif.tdata  <= 16'hxxxx;
                end
            end
        endtask
    endclass

    `include "ltc2630_model.svh"

    // ================================================================ environment
    class env;
        virtual axil_if axil_vif;
        virtual axis_if axis_vif;
        virtual pins_if pins;
        axil_master     axil;
        axis_src        src;
        ltc2630_model   dac;
        int             wt_depth_log2;
        logic [15:0]    wt[];           // shadow of the wavetable
        bit             sync_q[$];      // sync pin 3 aclk after each CS/LD rise

        function new(virtual axil_if a, virtual axis_if s, virtual pins_if p, int wt_log2);
            axil_vif = a; axis_vif = s; pins = p;
            wt_depth_log2 = wt_log2;
            axil = new(a);
            src  = new(s);
            dac  = new(p);
            wt   = new[1 << wt_log2];
            foreach (wt[i]) wt[i] = '0;
        endfunction

        task start();
            fork
                src.run();
                dac.run();
                sync_mon();
            join_none
        endtask

        task sync_mon();
            forever begin
                @(posedge pins.dac_cs_n);
                if (pins.aresetn !== 1'b1) continue;
                repeat (3) @(posedge pins.clk);
                sync_q.push_back(pins.sync);
            end
        endtask

        // wait for reset release and the power-up frame
        task init();
            wait (pins.aresetn === 1'b1);
            wait_quiet();
        endtask

        task wr(input logic [7:0] a, input logic [31:0] d); axil.write(a, d); endtask
        task rd(input logic [7:0] a, output logic [31:0] d); axil.read(a, d); endtask
        task wait_clk(input int n); repeat (n) @(posedge pins.clk); endtask

        // wait until no SPI activity for `quiet` aclk cycles (default > one frame)
        task wait_quiet(input int quiet = 200, input int max_cyc = 2000000);
            int q = 0, n = 0;
            while (q < quiet) begin
                @(posedge pins.clk);
                q = (pins.dac_cs_n === 1'b1) ? q + 1 : 0;
                n++;
                if (n > max_cyc) begin
                    tb_error("wait_quiet: SPI never went quiet");
                    return;
                end
            end
        endtask

        // frames logged so far / wait for n more
        function int n_frames(); return dac.frames.size(); endfunction
        task wait_frames(input int n, input int tmo_cyc = 2000000);
            int target = dac.frames.size() + n;
            int c = 0;
            while (dac.frames.size() < target) begin
                @(posedge pins.clk);
                if (++c > tmo_cyc) begin
                    tb_error($sformatf("wait_frames: %0d of %0d frames after %0d cycles", dac.frames.size(), target, c));
                    return;
                end
            end
        endtask
        function void clear_logs();
            dac.frames.delete();
            sync_q.delete();
        endfunction

        // wavetable: write entries [0, n) through WT_ADDR / WT_DATA (auto-increment)
        task load_wt(input logic [15:0] vals[]);
            wr(A_WT_ADDR, 0);
            foreach (vals[i]) begin
                wr(A_WT_DATA, {16'h0, vals[i]});
                wt[i] = vals[i];
            end
        endtask

        // reference DDS: sample k plays wt[(ph0 + k*inc) >> (32 - L)]
        function logic [31:0] phase_k(input logic [31:0] ph0, input logic [31:0] inc, input longint k);
            return ph0 + 32'(longint'(inc) * k);
        endfunction
        function logic [15:0] wt_at(input logic [31:0] ph);
            return wt[ph >> (32 - wt_depth_log2)];
        endfunction

        // reference pacer: the tick k cycles after the restart tick, k >= 1, is at
        // cycle offset ceil(k * 2^32 / rate) (accumulator cleared at restart)
        function longint tick_offset(input longint k, input logic [31:0] rate);
            longint num = k << 32;
            return (num + longint'(rate) - 1) / longint'(rate);
        endfunction

        function void report();
            $display("env: %0d LTC2630 words, %0d timing violations", dac.frames.size(), dac.n_violations);
        endfunction
    endclass

    `include "tests/test_base.sv"
    `include "test_list.svh"
endpackage
