// tb_if.sv: interfaces of the dac_awg testbench (tb_top, tb_pkg).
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

// AXI4-Stream (DUT slave). Driven by tb_pkg::axis_src.
interface axis_if (input logic clk);
    logic [15:0] tdata  = '0;
    logic        tvalid = 1'b0;
    logic        tready;
endinterface

// Everything else at the DUT boundary: reset, irq, sync, LTC2630 pins. cyc is a
// free-running aclk cycle counter (testbench time base).
interface pins_if (input logic clk);
    logic   aresetn;
    logic   irq;
    logic   sync;
    logic   dac_cs_n;
    logic   dac_sck;
    logic   dac_sdi;
    longint cyc = 0;
    always @(posedge clk) cyc <= cyc + 1;
endinterface
