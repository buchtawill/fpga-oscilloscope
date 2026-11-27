// tb_if.sv: interfaces of the ad9215_capture testbench (tb_top, tb_pkg).
`timescale 1ns / 1ps

// AXI4-Lite (DUT slave). Driven by tb_pkg::axil_master.
interface axil_if (input logic clk);
    logic [7:0]  awaddr;
    logic        awvalid = 1'b0;
    logic        awready;
    logic [31:0] wdata;
    logic [3:0]  wstrb;
    logic        wvalid = 1'b0;
    logic        wready;
    logic [1:0]  bresp;
    logic        bvalid;
    logic        bready = 1'b0;
    logic [7:0]  araddr;
    logic        arvalid = 1'b0;
    logic        arready;
    logic [31:0] rdata;
    logic [1:0]  rresp;
    logic        rvalid;
    logic        rready = 1'b0;
endinterface

// AXI4-Stream (DUT master). TREADY driven by tb_pkg::axis_sink.
interface axis_if (input logic clk);
    logic [15:0] tdata;
    logic        tvalid;
    logic        tready = 1'b0;
    logic        tlast;
endinterface

// Everything else at the DUT boundary: resets, ADC pins (driven by ad9215_bfm),
// trig_in, AFE outputs, irq. aclk_cyc / adc_cyc are free-running cycle counters
// of the two clocks (the testbench time base, not the DUT's).
interface pins_if (input logic aclk, input logic adc_clk);
    logic        aresetn;
    wire  [9:0]  adc_d;
    wire         adc_or;
    logic        adc_pdwn;
    logic        adc_clk_out;
    logic        trig_in = 1'b0;
    logic [1:0]  gain_ctl;
    logic [1:0]  k1k0;
    logic        k_50ohm;
    logic        k_acCplBar;
    logic        irq;
    longint      aclk_cyc = 0;
    longint      adc_cyc  = 0;
    always @(posedge aclk)    aclk_cyc <= aclk_cyc + 1;
    always @(posedge adc_clk) adc_cyc  <= adc_cyc + 1;
endinterface
