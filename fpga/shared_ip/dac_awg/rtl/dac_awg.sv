// dac_awg.sv: LTC2630 arbitrary waveform generator (top). Single clock (aclk, the AXI
// clock), no CDC. See agents/rtl/dac_awg_arch.md and rdl/dac_awg.rdl (register map and
// the exact sample formula).
//
//   dac_awg_regs (AXI4-Lite, PeakRDL)
//   pacer:  32-bit NCO, one tick per carry (+ one tick at ENABLE rise / RESTART)
//   source: DC_VALUE | DDS (phase accumulator + wavetable BRAM, CPU-loaded via WT_DATA)
//           | AXIS stream (one word popped per tick, underflow holds the last value)
//   scale:  code = sat12(OFFSET + floor((s * GAIN + 2^16) / 2^17))   (DSP multiply)
//   ltc2630_ctrl -> spi_master (common) -> LTC2630 pins
// Sample pipeline: tick (stage 0) -> 1 BRAM read / stream capture -> 2 source mux
// -> 3 multiply -> 4 offset + saturate -> ltc2630_ctrl pending slot -> SPI frame.
`timescale 1ns / 1ps
module dac_awg #(
    parameter int WT_DEPTH_LOG2 = 12        // wavetable entries = 2^WT_DEPTH_LOG2 (16 bit)
) (
    input  logic        aclk,
    input  logic        aresetn,
    // AXI4-Lite slave
    input  logic [7:0]  s_axil_awaddr,
    input  logic [2:0]  s_axil_awprot,
    input  logic        s_axil_awvalid,
    output logic        s_axil_awready,
    input  logic [31:0] s_axil_wdata,
    input  logic [3:0]  s_axil_wstrb,
    input  logic        s_axil_wvalid,
    output logic        s_axil_wready,
    output logic [1:0]  s_axil_bresp,
    output logic        s_axil_bvalid,
    input  logic        s_axil_bready,
    input  logic [7:0]  s_axil_araddr,
    input  logic [2:0]  s_axil_arprot,
    input  logic        s_axil_arvalid,
    output logic        s_axil_arready,
    output logic [31:0] s_axil_rdata,
    output logic [1:0]  s_axil_rresp,
    output logic        s_axil_rvalid,
    input  logic        s_axil_rready,
    // AXI4-Stream slave (stream mode samples, signed Q15; TLAST ignored)
    input  logic [15:0] s_axis_tdata,
    input  logic        s_axis_tvalid,
    output logic        s_axis_tready,
    output logic        irq,
    output logic        sync,               // DDS phase < 1/2 of the sample on the DAC
    // LTC2630
    output logic        dac_cs_n,
    output logic        dac_sck,
    output logic        dac_sdi
);
    localparam int L = WT_DEPTH_LOG2;
    localparam logic [1:0] SRC_DC = 2'd0, SRC_DDS = 2'd1, SRC_STREAM = 2'd2;

    logic rst = 1'b1;                 // init: in reset from configuration until the first aclk edge
    always_ff @(posedge aclk) rst <= !aresetn;

    // ================================================================ registers
    dac_awg_regs_pkg::dac_awg_regs__in_t  hwif_in;
    dac_awg_regs_pkg::dac_awg_regs__out_t hwif_out;

    dac_awg_regs u_regs (
        .clk            (aclk),
        .rst            (rst),
        .s_axil_awready (s_axil_awready),
        .s_axil_awvalid (s_axil_awvalid),
        .s_axil_awaddr  (s_axil_awaddr),
        .s_axil_awprot  (s_axil_awprot),
        .s_axil_wready  (s_axil_wready),
        .s_axil_wvalid  (s_axil_wvalid),
        .s_axil_wdata   (s_axil_wdata),
        .s_axil_wstrb   (s_axil_wstrb),
        .s_axil_bready  (s_axil_bready),
        .s_axil_bvalid  (s_axil_bvalid),
        .s_axil_bresp   (s_axil_bresp),
        .s_axil_arready (s_axil_arready),
        .s_axil_arvalid (s_axil_arvalid),
        .s_axil_araddr  (s_axil_araddr),
        .s_axil_arprot  (s_axil_arprot),
        .s_axil_rready  (s_axil_rready),
        .s_axil_rvalid  (s_axil_rvalid),
        .s_axil_rdata   (s_axil_rdata),
        .s_axil_rresp   (s_axil_rresp),
        .hwif_in        (hwif_in),
        .hwif_out       (hwif_out)
    );

    wire        en      = hwif_out.CTRL.ENABLE.value;
    wire [1:0]  src     = hwif_out.CTRL.SOURCE.value;
    wire [31:0] rate    = hwif_out.RATE_INC.RATE_INC.value;
    wire [31:0] ph_inc  = hwif_out.PHASE_INC.PHASE_INC.value;
    wire [31:0] ph_off  = hwif_out.PHASE_OFFSET.PHASE.value;
    wire [31:0] n_wraps = hwif_out.BURST_COUNT.NUM_WRAPS.value;

    // ================================================================ control / pacer
    logic        en_q, restart, running, burst_done, tick, tick_eff;
    logic [31:0] acc, phase, wraps;
    logic        burst_set;

    always_ff @(posedge aclk) en_q <= rst ? 1'b0 : en;
    assign restart  = hwif_out.CTRL.RESTART.value || (en && !en_q);
    assign running  = en && !burst_done;
    assign tick_eff = tick && running;

    // stage 0: wavetable address and sync tag of this sample = current phase
    wire [L-1:0] dds_addr = phase[31 -: L];
    wire         tag0     = !phase[31];
    wire [32:0]  ph_sum   = {1'b0, phase} + {1'b0, ph_inc};

    always_ff @(posedge aclk) begin
        burst_set <= 1'b0;
        if (rst) begin
            acc        <= '0;
            tick       <= 1'b0;
            phase      <= '0;
            wraps      <= '0;
            burst_done <= 1'b0;
        end else if (restart) begin
            acc        <= '0;
            tick       <= en;            // first sample right away
            phase      <= ph_off;
            wraps      <= '0;
            burst_done <= 1'b0;
        end else begin
            logic [32:0] a;
            a    = {1'b0, acc} + {1'b0, rate};
            acc  <= running ? a[31:0] : acc;
            tick <= running && a[32];
            if (tick_eff) begin
                phase <= ph_sum[31:0];
                // burst: count phase wraps in DDS mode; the sample that wraps is the last one
                if (src == SRC_DDS && ph_sum[32] && n_wraps != 0) begin
                    wraps <= wraps + 1;
                    if (wraps + 1 == n_wraps) begin
                        burst_done <= 1'b1;
                        burst_set  <= 1'b1;
                    end
                end
            end
        end
    end

    // ================================================================ wavetable (BRAM)
    // port A: CPU through WT_ADDR / WT_DATA (1-cycle read); port B: DDS read
    logic [15:0] wt [2**L];
    logic [15:0] cpu_rd_q, dds_q;
    logic        cpu_rd_ack = 1'b0;
    wire  [L-1:0] cpu_addr = hwif_out.WT_ADDR.ADDR.value[L-1:0];
    wire          wt_req   = hwif_out.WT_DATA.req;
    wire          wt_wr    = wt_req && hwif_out.WT_DATA.req_is_wr;

    initial for (int i = 0; i < 2**L; i++) wt[i] = '0;

    always_ff @(posedge aclk) begin
        if (wt_wr) wt[cpu_addr] <= hwif_out.WT_DATA.wr_data.VALUE_Q15;
        cpu_rd_q <= wt[cpu_addr];
    end
    always_ff @(posedge aclk) dds_q <= wt[dds_addr];
    always_ff @(posedge aclk) cpu_rd_ack <= rst ? 1'b0 : (wt_req && !hwif_out.WT_DATA.req_is_wr);

    assign hwif_in.WT_DATA.wr_ack            = wt_wr;
    assign hwif_in.WT_DATA.rd_ack            = cpu_rd_ack;
    assign hwif_in.WT_DATA.rd_data.VALUE_Q15 = cpu_rd_q;
    assign hwif_in.WT_DATA.rd_data._reserved_31_16 = '0;
    assign hwif_in.WT_ADDR.ADDR.we           = wt_req;
    logic [L-1:0] cpu_addr_inc;                 // wraps at the table depth
    assign cpu_addr_inc                      = cpu_addr + 1'b1;
    assign hwif_in.WT_ADDR.ADDR.next         = 16'(cpu_addr_inc);

    // ================================================================ stream input
    logic [15:0] strm_q;
    logic        underflow;
    assign s_axis_tready = tick_eff && (src == SRC_STREAM);
    always_ff @(posedge aclk) begin
        underflow <= 1'b0;
        if (rst) strm_q <= '0;
        else if (s_axis_tready) begin
            if (s_axis_tvalid) strm_q <= s_axis_tdata;
            else underflow <= 1'b1;
        end
    end

    // ================================================================ sample pipeline
    logic               v1, v2, v3, v4;
    logic               tag1, tag2, tag3, tag4;
    logic [1:0]         src1;
    logic signed [15:0] s2;
    logic signed [33:0] p3;
    logic [11:0]        code4;
    logic               clip;
    wire  signed [17:0] gain   = hwif_out.GAIN.GAIN_Q13.value;
    wire         [11:0] offset = hwif_out.OFFSET.CODE.value;

    always_ff @(posedge aclk) begin
        clip <= 1'b0;
        if (rst) begin
            {v1, v2, v3, v4} <= '0;
        end else begin
            v1 <= tick_eff; v2 <= v1; v3 <= v2; v4 <= v3;
        end
        // stage 1: BRAM read (dds_q) / stream word (strm_q) in flight
        src1 <= src;
        tag1 <= tag0;
        // stage 2: source mux
        case (src1)
            SRC_DDS:    s2 <= dds_q;
            SRC_STREAM: s2 <= strm_q;
            default:    s2 <= hwif_out.DC_VALUE.VALUE_Q15.value;
        endcase
        tag2 <= (src1 == SRC_DDS) && tag1;
        // stage 3: multiply
        p3   <= s2 * gain;
        tag3 <= tag2;
        // stage 4: offset, round, saturate
        begin
            logic signed [35:0] sum;
            logic signed [18:0] q;
            sum = $signed({5'b0, offset, 17'b0}) + 36'(p3) + 36'sd65536;
            q   = 19'(sum >>> 17);
            if (q < 0)          begin code4 <= 12'd0;    clip <= v3; end
            else if (q > 4095)  begin code4 <= 12'd4095; clip <= v3; end
            else                      code4 <= q[11:0];
        end
        tag4 <= tag3;
    end

    // ================================================================ LTC2630
    logic        pending, overrun, frame_done, spi_busy, ref_applied, pd_applied;
    logic [3:0]  last_cmd;
    logic [11:0] last_code;
    wire         pipe_busy = tick_eff | v1 | v2 | v3 | v4;

    ltc2630_ctrl u_ltc (
        .clk             (aclk),
        .rst             (rst),
        .ref_vcc         (hwif_out.DAC_CFG.REF_VCC.value),
        .pdown           (hwif_out.DAC_CFG.PDOWN.value),
        .half_period     (hwif_out.SPI_CFG.HALF_PERIOD.value),
        .cs_gap          (hwif_out.SPI_CFG.CS_GAP.value),
        .upd_valid       (v4),
        .upd_code        (code4),
        .upd_tag         (tag4),
        .idle_req        (!running && !pipe_busy),
        .idle_code       (offset),
        .pending         (pending),
        .overrun         (overrun),
        .frame_start     (),
        .frame_done      (frame_done),
        .last_cmd        (last_cmd),
        .last_code       (last_code),
        .ref_vcc_applied (ref_applied),
        .pdown_applied   (pd_applied),
        .spi_busy        (spi_busy),
        .sync            (sync),
        .dac_sck         (dac_sck),
        .dac_sdi         (dac_sdi),
        .dac_cs_n        (dac_cs_n)
    );

    // ================================================================ status / counters / irq
    logic [31:0] n_frames;
    logic [15:0] n_overrun, n_underflow;
    always_ff @(posedge aclk) begin
        if (rst) begin
            n_frames    <= '0;
            n_overrun   <= '0;
            n_underflow <= '0;
            irq         <= 1'b0;
        end else begin
            n_frames <= n_frames + frame_done;
            if (overrun   && n_overrun   != '1) n_overrun   <= n_overrun + 1;
            if (underflow && n_underflow != '1) n_underflow <= n_underflow + 1;
            irq <= |{hwif_out.IRQ_STATUS.BURST_DONE.value & hwif_out.IRQ_ENABLE.BURST_DONE.value,
                     hwif_out.IRQ_STATUS.UNDERFLOW.value  & hwif_out.IRQ_ENABLE.UNDERFLOW.value,
                     hwif_out.IRQ_STATUS.OVERRUN.value    & hwif_out.IRQ_ENABLE.OVERRUN.value,
                     hwif_out.IRQ_STATUS.CLIP.value       & hwif_out.IRQ_ENABLE.CLIP.value};
        end
    end

    assign hwif_in.PARAMS.WT_DEPTH_LOG2.next  = 5'(L);
    assign hwif_in.STATUS.RUNNING.next        = running;
    assign hwif_in.STATUS.BURST_DONE.next     = burst_done;
    assign hwif_in.STATUS.SPI_BUSY.next       = spi_busy;
    assign hwif_in.STATUS.DAC_PDOWN.next      = pd_applied;
    assign hwif_in.STATUS.DAC_REF_VCC.next    = ref_applied;
    assign hwif_in.IRQ_STATUS.BURST_DONE.hwset = burst_set;
    assign hwif_in.IRQ_STATUS.UNDERFLOW.hwset  = underflow;
    assign hwif_in.IRQ_STATUS.OVERRUN.hwset    = overrun;
    assign hwif_in.IRQ_STATUS.CLIP.hwset       = clip;
    assign hwif_in.LAST_FRAME.CODE.next       = last_code;
    assign hwif_in.LAST_FRAME.CMD.next        = last_cmd;
    assign hwif_in.FRAME_COUNT.NUM_FRAMES.next = n_frames;
    assign hwif_in.ERR_COUNT.OVERRUN.next     = n_overrun;
    assign hwif_in.ERR_COUNT.UNDERFLOW.next   = n_underflow;
endmodule
