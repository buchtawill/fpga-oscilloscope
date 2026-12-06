// tb_sva.sv: protocol / invariant assertions, bound into every ad9215_capture
// instance. Failures count as testbench errors (tb_pkg::tb_error), so any SVA
// failure fails the test. Internal signals are used here only (never for checking
// record contents, which the ref model derives from the DUT inputs).
`timescale 1ns / 1ps
module ad9215_capture_sva #(
    parameter int   DEPTH_LOG2 = 15,
    parameter logic K_50OHM_ON = 1'b1
) (
    input logic        aclk,
    input logic        aresetn,
    input logic        adc_clk,
    input logic        rst_c,
    // AXI4-Lite
    input logic        s_axil_awvalid, s_axil_awready, s_axil_wvalid, s_axil_wready,
    input logic        s_axil_bvalid, s_axil_bready, s_axil_arvalid, s_axil_arready,
    input logic        s_axil_rvalid, s_axil_rready,
    input logic [3:0]  s_axil_wstrb,
    input logic [1:0]  s_axil_bresp, s_axil_rresp,
    input logic [31:0] s_axil_rdata,
    // AXIS
    input logic [15:0] m_axis_tdata,
    input logic        m_axis_tvalid, m_axis_tready, m_axis_tlast,
    // outputs
    input logic        irq, adc_pdwn, k_50ohm, k_acCplBar,
    input logic [1:0]  gain_ctl, k1k0,
    // internal
    input logic        lowz_clamp,      // ERR_STATUS.LOWZ_CLAMP
    input logic        afe_k50,         // AFE.K_50OHM register
    input logic        wr_en,
    input logic [2:0]  acq_state,
    input logic        ro_busy
);
    import tb_pkg::*;

    // (xsim: explicit clock per assertion, no default clocking / disable iff)
    // ---- AXI4-Stream master
    a_axis_hold: assert property (@(posedge aclk) disable iff (!aresetn)
                                  m_axis_tvalid && !m_axis_tready |=>
                                  m_axis_tvalid && $stable(m_axis_tdata) && $stable(m_axis_tlast))
        else tb_error("SVA a_axis_hold: TVALID dropped or TDATA/TLAST changed while stalled");
    a_axis_known: assert property (@(posedge aclk) disable iff (!aresetn)
                                   !$isunknown({m_axis_tvalid, m_axis_tlast}))
        else tb_error("SVA a_axis_known: X on TVALID / TLAST");
    a_axis_data: assert property (@(posedge aclk) disable iff (!aresetn)
                                  m_axis_tvalid |-> !$isunknown(m_axis_tdata))
        else tb_error("SVA a_axis_data: X on TDATA while TVALID");
    a_axis_idle: assert property (@(posedge aclk) disable iff (!aresetn) !ro_busy |-> !m_axis_tvalid)
        else tb_error("SVA a_axis_idle: TVALID while the readout is idle");

    // ---- AXI4-Lite slave
    // the registers are 32-bit access only: every write the TB issues is a full word
    a_wstrb_full: assert property (@(posedge aclk) disable iff (!aresetn)
                                   s_axil_wvalid |-> s_axil_wstrb == 4'hF)
        else tb_error($sformatf("SVA a_wstrb_full: AXI-Lite write with WSTRB %b (32-bit accesses only)", s_axil_wstrb));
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

    // ---- pins
    a_out_known: assert property (@(posedge aclk) disable iff (!aresetn)
                                  !$isunknown({irq, adc_pdwn, k_50ohm, k_acCplBar, gain_ctl, k1k0}))
        else tb_error("SVA a_out_known: X on irq / PDWN / AFE outputs");
    // low-Z clamp: k_50ohm = K_50OHM_ON while ERR_STATUS.LOWZ_CLAMP, else AFE.K_50OHM (1 cycle later)
    logic clamp_q, afe_k50_q, k50_exp_ok;
    always_ff @(posedge aclk) begin
        clamp_q   <= lowz_clamp;
        afe_k50_q <= afe_k50;
    end
    assign k50_exp_ok = (k_50ohm == (clamp_q ? K_50OHM_ON : afe_k50_q));
    a_k50: assert property (@(posedge aclk) disable iff (!aresetn) ##2 k50_exp_ok)
        else tb_error("SVA a_k50: k_50ohm does not follow AFE.K_50OHM / the low-Z clamp");

    // ---- adc_clk domain
    a_state_legal: assert property (@(posedge adc_clk) disable iff (rst_c) acq_state <= 3'd4)
        else tb_error("SVA a_state_legal: illegal ACQ state");
    a_wr_states: assert property (@(posedge adc_clk) disable iff (rst_c)
                                  wr_en |-> (acq_state == 3'd1 || acq_state == 3'd2 || acq_state == 3'd3))
        else tb_error("SVA a_wr_states: ring write outside FILL / WAIT / POST");
endmodule

bind ad9215_capture ad9215_capture_sva #(.DEPTH_LOG2(DEPTH_LOG2), .K_50OHM_ON(K_50OHM_ON)) u_sva (
    .aclk, .aresetn, .adc_clk, .rst_c,
    .s_axil_awvalid, .s_axil_awready, .s_axil_wvalid, .s_axil_wready,
    .s_axil_bvalid, .s_axil_bready, .s_axil_arvalid, .s_axil_arready,
    .s_axil_rvalid, .s_axil_rready, .s_axil_wstrb, .s_axil_bresp, .s_axil_rresp, .s_axil_rdata,
    .m_axis_tdata, .m_axis_tvalid, .m_axis_tready, .m_axis_tlast,
    .irq, .adc_pdwn, .k_50ohm, .k_acCplBar, .gain_ctl, .k1k0,
    .lowz_clamp (hwif_out.ERR_STATUS.LOWZ_CLAMP.value),
    .afe_k50    (hwif_out.AFE.K_50OHM.value),
    .wr_en      (wr_en),
    .acq_state  (state_c),
    .ro_busy    (ro_busy)
);
