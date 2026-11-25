// axil_slave.v: minimal AXI4-Lite slave front end (no bursts, OKAY responses).
// Turns AXI-Lite transactions into a one-cycle write strobe and a read strobe
// with a combinational read-data input. One outstanding transaction per channel.
// Verilog-2001 so it can sit under a Vivado module reference.
`timescale 1ns / 1ps
module axil_slave #(
    parameter AW = 4
)(
    input  wire          aclk,
    input  wire          aresetn,
    // AXI4-Lite
    input  wire [AW-1:0] s_axi_awaddr,
    input  wire          s_axi_awvalid,
    output reg           s_axi_awready,
    input  wire [31:0]   s_axi_wdata,
    input  wire [3:0]    s_axi_wstrb,
    input  wire          s_axi_wvalid,
    output reg           s_axi_wready,
    output wire [1:0]    s_axi_bresp,
    output reg           s_axi_bvalid,
    input  wire          s_axi_bready,
    input  wire [AW-1:0] s_axi_araddr,
    input  wire          s_axi_arvalid,
    output reg           s_axi_arready,
    output reg  [31:0]   s_axi_rdata,
    output wire [1:0]    s_axi_rresp,
    output reg           s_axi_rvalid,
    input  wire          s_axi_rready,
    // register interface
    output reg           reg_we,     // one-cycle pulse
    output reg  [AW-1:0] reg_waddr,
    output reg  [31:0]   reg_wdata,
    output reg  [3:0]    reg_wstrb,
    output wire          reg_re,     // one-cycle pulse, same cycle reg_raddr is valid
    output wire [AW-1:0] reg_raddr,
    input  wire [31:0]   reg_rdata
);
    assign s_axi_bresp = 2'b00;
    assign s_axi_rresp = 2'b00;

    // Write: wait for AW and W together, handshake both, then respond.
    wire wr_go = s_axi_awvalid && s_axi_wvalid && !s_axi_awready && !s_axi_bvalid;
    always @(posedge aclk) begin
        if (!aresetn) begin
            s_axi_awready <= 1'b0;
            s_axi_wready  <= 1'b0;
            s_axi_bvalid  <= 1'b0;
            reg_we        <= 1'b0;
        end else begin
            reg_we <= 1'b0;
            if (s_axi_awready) begin            // handshake cycle
                s_axi_awready <= 1'b0;
                s_axi_wready  <= 1'b0;
                s_axi_bvalid  <= 1'b1;
                reg_we        <= 1'b1;
                reg_waddr     <= s_axi_awaddr;
                reg_wdata     <= s_axi_wdata;
                reg_wstrb     <= s_axi_wstrb;
            end else if (wr_go) begin
                s_axi_awready <= 1'b1;
                s_axi_wready  <= 1'b1;
            end
            if (s_axi_bvalid && s_axi_bready)
                s_axi_bvalid <= 1'b0;
        end
    end

    // Read: one-cycle arready, data sampled on the handshake cycle.
    assign reg_re    = s_axi_arready;   // arvalid is guaranteed high here
    assign reg_raddr = s_axi_araddr;
    always @(posedge aclk) begin
        if (!aresetn) begin
            s_axi_arready <= 1'b0;
            s_axi_rvalid  <= 1'b0;
            s_axi_rdata   <= 32'd0;
        end else begin
            s_axi_arready <= 1'b0;
            if (s_axi_arready) begin
                s_axi_rvalid <= 1'b1;
                s_axi_rdata  <= reg_rdata;
            end else if (s_axi_arvalid && !s_axi_rvalid) begin
                s_axi_arready <= 1'b1;
            end
            if (s_axi_rvalid && s_axi_rready)
                s_axi_rvalid <= 1'b0;
        end
    end
endmodule
