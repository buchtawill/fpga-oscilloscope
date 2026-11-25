// adc_capture.v: AD9215 sample capture -> AXI-Stream frames for AXI DMA (S2MM).
//
// ADC domain (adc_clk): register 10-bit data + OR in the IOBs and push them into
// an async FIFO while a capture is running.
// AXI domain (aclk): stream FRAME_LEN samples, assert TLAST on the last one.
// Between frames the FIFO is drained so every frame starts with fresh samples.
//
// Sample word (16 bit): {adc_or, 5'b0, adc_data[9:0]}
//
// Registers (AXI-Lite, byte offsets):
//   0x00 CTRL      [0] START (write 1, self-clearing)  [1] ABORT (write 1)
//   0x04 FRAME_LEN samples per frame (>= 2)
//   0x08 STATUS    [0] BUSY (ro)  [1] OVERFLOW (W1C)  [2] ADC_OR seen (W1C)
//   0x0C LAST      last sample streamed (ro)
//   0x10 ID        0xADC0_0001
//
// TODO: hardware trigger (level/edge), pre-trigger buffer, decimation.
`timescale 1ns / 1ps
module adc_capture #(
    parameter FIFO_DEPTH = 1024
)(
    // ADC
    input  wire        adc_clk,
    input  wire [9:0]  adc_data,
    input  wire        adc_or,
    output wire        adc_clk_out,     // forwarded sample clock to the AD9215
    // AXI
    input  wire        aclk,
    input  wire        aresetn,
    input  wire [4:0]  s_axi_awaddr,
    input  wire        s_axi_awvalid,
    output wire        s_axi_awready,
    input  wire [31:0] s_axi_wdata,
    input  wire [3:0]  s_axi_wstrb,
    input  wire        s_axi_wvalid,
    output wire        s_axi_wready,
    output wire [1:0]  s_axi_bresp,
    output wire        s_axi_bvalid,
    input  wire        s_axi_bready,
    input  wire [4:0]  s_axi_araddr,
    input  wire        s_axi_arvalid,
    output wire        s_axi_arready,
    output wire [31:0] s_axi_rdata,
    output wire [1:0]  s_axi_rresp,
    output wire        s_axi_rvalid,
    input  wire        s_axi_rready,
    output wire [15:0] m_axis_tdata,
    output wire [1:0]  m_axis_tkeep,
    output wire        m_axis_tvalid,
    input  wire        m_axis_tready,
    output wire        m_axis_tlast
);
    // ---------------- registers ----------------
    wire        reg_we, reg_re;
    wire [4:0]  reg_waddr, reg_raddr;
    wire [31:0] reg_wdata;
    wire [3:0]  reg_wstrb;
    reg  [31:0] reg_rdata;

    axil_slave #(.AW(5)) u_axil (
        .aclk(aclk), .aresetn(aresetn),
        .s_axi_awaddr(s_axi_awaddr), .s_axi_awvalid(s_axi_awvalid), .s_axi_awready(s_axi_awready),
        .s_axi_wdata(s_axi_wdata), .s_axi_wstrb(s_axi_wstrb), .s_axi_wvalid(s_axi_wvalid), .s_axi_wready(s_axi_wready),
        .s_axi_bresp(s_axi_bresp), .s_axi_bvalid(s_axi_bvalid), .s_axi_bready(s_axi_bready),
        .s_axi_araddr(s_axi_araddr), .s_axi_arvalid(s_axi_arvalid), .s_axi_arready(s_axi_arready),
        .s_axi_rdata(s_axi_rdata), .s_axi_rresp(s_axi_rresp), .s_axi_rvalid(s_axi_rvalid), .s_axi_rready(s_axi_rready),
        .reg_we(reg_we), .reg_waddr(reg_waddr), .reg_wdata(reg_wdata), .reg_wstrb(reg_wstrb),
        .reg_re(reg_re), .reg_raddr(reg_raddr), .reg_rdata(reg_rdata)
    );

    reg  [31:0] frame_len;
    reg         busy, ovf_sticky, or_sticky;
    reg  [31:0] count;
    reg  [15:0] last_sample;
    wire        ovf_pulse;

    wire wr_ctrl   = reg_we && reg_waddr[4:2] == 3'd0;
    wire start     = wr_ctrl && reg_wdata[0] && !busy;
    wire abort     = wr_ctrl && reg_wdata[1];

    always @(*) begin
        case (reg_raddr[4:2])
            3'd0:    reg_rdata = 32'd0;
            3'd1:    reg_rdata = frame_len;
            3'd2:    reg_rdata = {29'd0, or_sticky, ovf_sticky, busy};
            3'd3:    reg_rdata = {16'd0, last_sample};
            3'd4:    reg_rdata = 32'hADC0_0001;
            default: reg_rdata = 32'd0;
        endcase
    end

    // ---------------- CDC: capture enable -> adc_clk ----------------
    wire capture_adc;
    xpm_cdc_single #(.DEST_SYNC_FF(3), .SRC_INPUT_REG(1)) u_cdc_en (
        .src_clk(aclk), .src_in(busy), .dest_clk(adc_clk), .dest_out(capture_adc));

    // ---------------- ADC domain ----------------
    wire adc_rst;   // FIFO reset must be synchronous to wr_clk
    xpm_cdc_async_rst #(.DEST_SYNC_FF(4), .RST_ACTIVE_HIGH(1)) u_cdc_rst (
        .src_arst(!aresetn), .dest_clk(adc_clk), .dest_arst(adc_rst));

    (* IOB = "TRUE" *) reg [9:0] adc_data_q;
    (* IOB = "TRUE" *) reg       adc_or_q;
    always @(posedge adc_clk) begin
        adc_data_q <= adc_data;
        adc_or_q   <= adc_or;
    end

    // Forward the sample clock through an ODDR (clock forwarding best practice)
    ODDR #(.DDR_CLK_EDGE("SAME_EDGE"), .INIT(1'b0), .SRTYPE("SYNC")) u_clk_fwd (
        .Q(adc_clk_out), .C(adc_clk), .CE(1'b1), .D1(1'b1), .D2(1'b0), .R(1'b0), .S(1'b0));

    wire        fifo_full, fifo_empty, wr_rst_busy, rd_rst_busy, fifo_rd;
    wire [15:0] fifo_dout;
    wire        fifo_wr = capture_adc && !fifo_full && !wr_rst_busy;
    wire        ovf_adc = capture_adc && fifo_full;

    xpm_cdc_pulse #(.DEST_SYNC_FF(3), .REG_OUTPUT(1), .RST_USED(0)) u_cdc_ovf (
        .src_clk(adc_clk), .src_pulse(ovf_adc), .src_rst(1'b0),
        .dest_clk(aclk), .dest_pulse(ovf_pulse), .dest_rst(1'b0));

    xpm_fifo_async #(
        .FIFO_MEMORY_TYPE("block"),
        .FIFO_WRITE_DEPTH(FIFO_DEPTH),
        .WRITE_DATA_WIDTH(16),
        .READ_DATA_WIDTH(16),
        .READ_MODE("fwft"),
        .FIFO_READ_LATENCY(0),
        .CDC_SYNC_STAGES(3),
        .USE_ADV_FEATURES("0000")
    ) u_fifo (
        .rst(adc_rst),
        .wr_clk(adc_clk), .wr_en(fifo_wr), .din({adc_or_q, 5'd0, adc_data_q}),
        .full(fifo_full), .wr_rst_busy(wr_rst_busy),
        .rd_clk(aclk), .rd_en(fifo_rd), .dout(fifo_dout), .empty(fifo_empty),
        .rd_rst_busy(rd_rst_busy),
        .sleep(1'b0), .injectsbiterr(1'b0), .injectdbiterr(1'b0),
        .overflow(), .prog_full(), .wr_data_count(), .almost_full(), .wr_ack(),
        .underflow(), .prog_empty(), .rd_data_count(), .almost_empty(), .data_valid(),
        .sbiterr(), .dbiterr()
    );

    // ---------------- AXI domain ----------------
    wire fifo_ok  = !fifo_empty && !rd_rst_busy;
    wire beat     = busy && fifo_ok && m_axis_tready;
    wire drain    = !busy && fifo_ok;                 // discard stale samples
    assign fifo_rd = beat || drain;

    assign m_axis_tdata  = fifo_dout;
    assign m_axis_tkeep  = 2'b11;
    assign m_axis_tvalid = busy && fifo_ok;
    assign m_axis_tlast  = (count == frame_len - 1);

    always @(posedge aclk) begin
        if (!aresetn) begin
            frame_len  <= 32'd1024;
            busy       <= 1'b0;
            count      <= 32'd0;
            ovf_sticky <= 1'b0;
            or_sticky  <= 1'b0;
            last_sample <= 16'd0;
        end else begin
            if (reg_we && reg_waddr[4:2] == 3'd1 && !busy)
                frame_len <= (reg_wdata < 2) ? 32'd2 : reg_wdata;
            if (reg_we && reg_waddr[4:2] == 3'd2) begin
                if (reg_wdata[1]) ovf_sticky <= 1'b0;
                if (reg_wdata[2]) or_sticky  <= 1'b0;
            end
            if (ovf_pulse) ovf_sticky <= 1'b1;

            if (start) begin
                busy  <= 1'b1;
                count <= 32'd0;
            end else if (abort) begin
                busy  <= 1'b0;
            end else if (beat) begin
                last_sample <= fifo_dout;
                if (fifo_dout[15]) or_sticky <= 1'b1;
                if (m_axis_tlast) busy  <= 1'b0;
                else              count <= count + 1;
            end
        end
    end
endmodule
