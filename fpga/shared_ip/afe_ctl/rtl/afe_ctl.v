// afe_ctl.v: analog front end controller (relay / gain drive).
//
// Registers (AXI-Lite, byte offsets):
//   0x00 RELAY  [1:0] GAIN_CTL  [3:2] K1K0  [4] K_50OHM  [5] K_ACCPL_N
//   0x04 ID     0xAFE0_0001 (ro)
//
// Outputs are registered and held through reset at RESET_RELAY.
// TODO: auto-ranging (see archive/adc_bringup/src/hdl/attenuation_mux.v), which
//       needs the ADC code + OR from adc_capture; relay settle/blanking timer.
`timescale 1ns / 1ps
module afe_ctl #(
    parameter [5:0] RESET_RELAY = 6'b000000   // TODO: pick the safest (max attenuation) state
)(
    (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 aclk CLK" *)
    (* X_INTERFACE_PARAMETER = "ASSOCIATED_BUSIF s_axi, ASSOCIATED_RESET aresetn" *)
    input  wire        aclk,
    (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 aresetn RST" *)
    (* X_INTERFACE_PARAMETER = "POLARITY ACTIVE_LOW" *)
    input  wire        aresetn,
    input  wire [3:0]  s_axi_awaddr,
    input  wire        s_axi_awvalid,
    output wire        s_axi_awready,
    input  wire [31:0] s_axi_wdata,
    input  wire [3:0]  s_axi_wstrb,
    input  wire        s_axi_wvalid,
    output wire        s_axi_wready,
    output wire [1:0]  s_axi_bresp,
    output wire        s_axi_bvalid,
    input  wire        s_axi_bready,
    input  wire [3:0]  s_axi_araddr,
    input  wire        s_axi_arvalid,
    output wire        s_axi_arready,
    output wire [31:0] s_axi_rdata,
    output wire [1:0]  s_axi_rresp,
    output wire        s_axi_rvalid,
    input  wire        s_axi_rready,
    output wire [1:0]  gain_ctl,
    output wire [1:0]  k1k0,
    output wire        k_50ohm,
    output wire        k_acCplBar
);
    wire        reg_we, reg_re;
    wire [3:0]  reg_waddr, reg_raddr;
    wire [31:0] reg_wdata;
    wire [3:0]  reg_wstrb;
    reg  [31:0] reg_rdata;
    reg  [5:0]  relay;

    axil_slave #(.AW(4)) u_axil (
        .aclk(aclk), .aresetn(aresetn),
        .s_axi_awaddr(s_axi_awaddr), .s_axi_awvalid(s_axi_awvalid), .s_axi_awready(s_axi_awready),
        .s_axi_wdata(s_axi_wdata), .s_axi_wstrb(s_axi_wstrb), .s_axi_wvalid(s_axi_wvalid), .s_axi_wready(s_axi_wready),
        .s_axi_bresp(s_axi_bresp), .s_axi_bvalid(s_axi_bvalid), .s_axi_bready(s_axi_bready),
        .s_axi_araddr(s_axi_araddr), .s_axi_arvalid(s_axi_arvalid), .s_axi_arready(s_axi_arready),
        .s_axi_rdata(s_axi_rdata), .s_axi_rresp(s_axi_rresp), .s_axi_rvalid(s_axi_rvalid), .s_axi_rready(s_axi_rready),
        .reg_we(reg_we), .reg_waddr(reg_waddr), .reg_wdata(reg_wdata), .reg_wstrb(reg_wstrb),
        .reg_re(reg_re), .reg_raddr(reg_raddr), .reg_rdata(reg_rdata)
    );

    always @(*) begin
        case (reg_raddr[3:2])
            2'd0:    reg_rdata = {26'd0, relay};
            2'd1:    reg_rdata = 32'hAFE0_0001;
            default: reg_rdata = 32'd0;
        endcase
    end

    always @(posedge aclk) begin
        if (!aresetn)
            relay <= RESET_RELAY;
        else if (reg_we && reg_waddr[3:2] == 2'd0)
            relay <= reg_wdata[5:0];
    end

    assign gain_ctl   = relay[1:0];
    assign k1k0       = relay[3:2];
    assign k_50ohm    = relay[4];
    assign k_acCplBar = relay[5];
endmodule
