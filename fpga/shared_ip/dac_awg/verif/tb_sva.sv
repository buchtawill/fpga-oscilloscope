// tb_sva.sv: protocol / invariant assertions, bound into every dac_awg instance.
// Failures count as testbench errors (tb_pkg::tb_error).
`timescale 1ns / 1ps
module dac_awg_sva (
    input logic        aclk,
    input logic        aresetn,
    // AXI4-Lite
    input logic        s_axil_wvalid,
    input logic [3:0]  s_axil_wstrb,
    input logic        s_axil_bvalid, s_axil_bready, s_axil_rvalid, s_axil_rready,
    input logic [1:0]  s_axil_bresp, s_axil_rresp,
    input logic [31:0] s_axil_rdata,
    input logic        s_axil_awready, s_axil_wready, s_axil_arready,
    // AXIS slave
    input logic        s_axis_tready,
    // outputs
    input logic        irq, sync, dac_cs_n, dac_sck, dac_sdi,
    // internal
    input logic        running,
    input logic [1:0]  src,
    input logic        pending,
    input logic        spi_busy
);
    import tb_pkg::*;

    a_wstrb_full: assert property (@(posedge aclk) disable iff (!aresetn)
                                   s_axil_wvalid |-> s_axil_wstrb == 4'hF)
        else tb_error($sformatf("SVA a_wstrb_full: AXI-Lite write with WSTRB %b", s_axil_wstrb));
    a_b_hold: assert property (@(posedge aclk) disable iff (!aresetn)
                               s_axil_bvalid && !s_axil_bready |=> s_axil_bvalid)
        else tb_error("SVA a_b_hold: BVALID dropped before BREADY");
    a_r_hold: assert property (@(posedge aclk) disable iff (!aresetn)
                               s_axil_rvalid && !s_axil_rready |=> s_axil_rvalid && $stable(s_axil_rdata))
        else tb_error("SVA a_r_hold: RVALID dropped / RDATA changed before RREADY");
    a_bresp: assert property (@(posedge aclk) disable iff (!aresetn) s_axil_bvalid |-> s_axil_bresp == 2'b00)
        else tb_error("SVA a_bresp: BRESP not OKAY");
    a_rresp: assert property (@(posedge aclk) disable iff (!aresetn) s_axil_rvalid |-> s_axil_rresp == 2'b00)
        else tb_error("SVA a_rresp: RRESP not OKAY");
    a_axil_known: assert property (@(posedge aclk) disable iff (!aresetn)
                                   !$isunknown({s_axil_awready, s_axil_wready, s_axil_bvalid,
                                                s_axil_arready, s_axil_rvalid}))
        else tb_error("SVA a_axil_known: X on AXI-Lite handshake outputs");

    a_out_known: assert property (@(posedge aclk) disable iff (!aresetn)
                                  !$isunknown({irq, sync, dac_cs_n, dac_sck, dac_sdi, s_axis_tready}))
        else tb_error("SVA a_out_known: X on irq / sync / DAC pins / TREADY");
    // stream input only pops in stream mode while running
    a_tready: assert property (@(posedge aclk) disable iff (!aresetn)
                               s_axis_tready |-> running && src == 2'd2)
        else tb_error("SVA a_tready: TREADY outside stream mode");
    // SPI mode 0: SCK idles low while CS/LD is high
    a_sck_idle: assert property (@(posedge aclk) disable iff (!aresetn) dac_cs_n |-> !dac_sck)
        else tb_error("SVA a_sck_idle: SCK high while CS/LD high");
    a_cs_busy: assert property (@(posedge aclk) disable iff (!aresetn) !dac_cs_n |-> spi_busy)
        else tb_error("SVA a_cs_busy: CS/LD low while the SPI master is idle");
endmodule

bind dac_awg dac_awg_sva u_sva (
    .aclk, .aresetn,
    .s_axil_wvalid, .s_axil_wstrb, .s_axil_bvalid, .s_axil_bready, .s_axil_rvalid, .s_axil_rready,
    .s_axil_bresp, .s_axil_rresp, .s_axil_rdata, .s_axil_awready, .s_axil_wready, .s_axil_arready,
    .s_axis_tready,
    .irq, .sync, .dac_cs_n, .dac_sck, .dac_sdi,
    .running  (running),
    .src      (src),
    .pending  (pending),
    .spi_busy (spi_busy)
);
