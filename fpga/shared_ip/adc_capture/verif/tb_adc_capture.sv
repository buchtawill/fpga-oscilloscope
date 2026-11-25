// tb_adc_capture.sv: self-checking testbench for adc_capture.
// ADC drives a 10-bit ramp at 50 MHz; AXI side runs at ~87.5 MHz with random
// TREADY back-pressure. Checks: frame length, TLAST position, consecutive
// samples, BUSY clearing, ID register.
`timescale 1ns / 1ps
module tb_adc_capture;
    localparam int FRAME = 300;

    logic adc_clk = 0, aclk = 0, aresetn = 0;
    always #10    adc_clk = ~adc_clk;   // 50 MHz
    always #5.714 aclk    = ~aclk;      // ~87.5 MHz

    logic [9:0] adc_data = 0;
    logic       adc_or   = 0;
    always @(posedge adc_clk) begin
        adc_data <= adc_data + 1;
        adc_or   <= (adc_data == 10'h3FF);
    end

    logic [4:0]  awaddr, araddr;
    logic        awvalid, wvalid, bready, arvalid, rready;
    logic [31:0] wdata;
    wire         awready, wready, bvalid, arready, rvalid;
    wire  [1:0]  bresp, rresp;
    wire  [31:0] rdata;
    wire  [15:0] tdata;
    wire  [1:0]  tkeep;
    wire         tvalid, tlast;
    logic        tready;

    adc_capture_wrapper dut (
        .adc_clk(adc_clk), .adc_data(adc_data), .adc_or(adc_or), .adc_clk_out(),
        .aclk(aclk), .aresetn(aresetn),
        .s_axi_awaddr(awaddr), .s_axi_awvalid(awvalid), .s_axi_awready(awready),
        .s_axi_wdata(wdata), .s_axi_wstrb(4'hF), .s_axi_wvalid(wvalid), .s_axi_wready(wready),
        .s_axi_bresp(bresp), .s_axi_bvalid(bvalid), .s_axi_bready(bready),
        .s_axi_araddr(araddr), .s_axi_arvalid(arvalid), .s_axi_arready(arready),
        .s_axi_rdata(rdata), .s_axi_rresp(rresp), .s_axi_rvalid(rvalid), .s_axi_rready(rready),
        .m_axis_tdata(tdata), .m_axis_tkeep(tkeep), .m_axis_tvalid(tvalid),
        .m_axis_tready(tready), .m_axis_tlast(tlast));

    task automatic axil_write(input [4:0] a, input [31:0] d);
        @(posedge aclk);
        awaddr <= a; wdata <= d; awvalid <= 1; wvalid <= 1; bready <= 1;
        do @(posedge aclk); while (!(awvalid && awready));
        awvalid <= 0; wvalid <= 0;
        while (!bvalid) @(posedge aclk);
        @(posedge aclk); bready <= 0;
    endtask

    task automatic axil_read(input [4:0] a, output [31:0] d);
        @(posedge aclk);
        araddr <= a; arvalid <= 1; rready <= 1;
        do @(posedge aclk); while (!(arvalid && arready));
        arvalid <= 0;
        while (!rvalid) @(posedge aclk);
        d = rdata;
        @(posedge aclk); rready <= 0;
    endtask

    always @(posedge aclk) tready <= ($urandom_range(0, 3) != 0);

    int errors = 0;
    task automatic check(input bit cond, input string msg);
        if (!cond) begin errors++; $error("%s", msg); end
    endtask

    task automatic capture_frame(input int n);
        int got = 0; logic [9:0] prev; logic [31:0] st;
        axil_write(5'h04, n);
        axil_write(5'h00, 32'h1);
        while (got < n) begin
            @(posedge aclk);
            if (tvalid && tready) begin
                if (got > 0) check(tdata[9:0] == prev + 10'd1,
                    $sformatf("non-consecutive sample %0d: %h after %h", got, tdata[9:0], prev));
                check(tlast == (got == n - 1), $sformatf("TLAST wrong at sample %0d", got));
                prev = tdata[9:0];
                got++;
            end
        end
        repeat (5) @(posedge aclk);
        check(!tvalid, "TVALID still high after frame");
        axil_read(5'h08, st);
        check(st[0] == 0, "BUSY did not clear");
        check(st[1] == 0, "unexpected OVERFLOW");
        $display("frame of %0d samples OK (status=%h)", n, st);
    endtask

    initial begin
        logic [31:0] id;
        {awvalid, wvalid, bready, arvalid, rready} = '0;
        awaddr = 0; araddr = 0; wdata = 0;
        repeat (20) @(posedge aclk);
        aresetn = 1;
        repeat (40) @(posedge aclk);     // xpm fifo reset busy

        axil_read(5'h10, id);
        check(id == 32'hADC0_0001, $sformatf("bad ID %h", id));

        capture_frame(FRAME);
        repeat (200) @(posedge aclk);
        capture_frame(17);

        if (errors == 0) $display("PASS");
        else             $display("FAIL: %0d errors", errors);
        $finish;
    end

    initial begin
        #2ms $display("FAIL: timeout"); $finish;
    end
endmodule
