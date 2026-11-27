// ad9215_capture.sv: AD9215 ADC capture + analog front end controller (top).
// See agents/rtl/ad9215_capture_arch.md and rdl/ad9215_capture.rdl.
//
// adc_clk domain:  ad9215_adc_if -> ad9215_test_src -> ad9215_decim -> ad9215_trigger
//                  -> ad9215_acq (ring FSM) -> BRAM write port
//                  ad9215_lowz_det on the raw ADC OR pin
// aclk domain:     ad9215_capture_regs (AXI4-Lite) <-> ad9215_ctrl
//                  ad9215_readout: BRAM read port -> AXIS (header + samples + trailer)
// CDC (XPM only):  cmd    aclk -> adc_clk  ad9215_cdc_hs (xpm_cdc_handshake), cmd_t
//                  live   aclk -> adc_clk  ad9215_cdc_hs, live_cfg_t (re-sent continuously)
//                  state  adc_clk -> aclk  ad9215_cdc_hs, acq_state_e (on change)
//                  events adc_clk -> aclk  ad9215_cdc_hs, evt_t
//                  low-Z  adc_clk -> aclk  xpm_cdc_pulse
//                  trig_in async -> adc_clk xpm_cdc_single
//                  reset  aclk -> adc_clk  xpm_cdc_async_rst
//                  ring   xpm_memory_sdpram, independent clocks
// Clocks: aclk 87.5 MHz (regs, AXIS, BRAM read), adc_clk 50 MHz (up to 100 MHz)
// from a clk_wiz outside the core. aresetn: active-low, synchronous to aclk.
`timescale 1ns / 1ps
module ad9215_capture
    import ad9215_capture_pkg::*;
#(
    parameter int   DEPTH_LOG2 = 15,     // ring depth = 2^DEPTH_LOG2 16-bit words
    parameter logic K_50OHM_ON = 1'b1    // k_50ohm level that engages 50 ohm (unverified)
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
    // AXI4-Stream master (to AXI DMA S2MM)
    output logic [15:0] m_axis_tdata,
    output logic        m_axis_tvalid,
    input  logic        m_axis_tready,
    output logic        m_axis_tlast,
    output logic        irq,
    // ADC
    input  logic        adc_clk,
    input  logic [9:0]  adc_d,
    input  logic        adc_or,
    output logic        adc_clk_out,
    output logic        adc_pdwn,
    input  logic        trig_in,
    // analog front end
    output logic [1:0]  gain_ctl,
    output logic [1:0]  k1k0,
    output logic        k_50ohm,
    output logic        k_acCplBar
);
    // ================================================================ resets
    logic rst_a, rst_c;
    always_ff @(posedge aclk) rst_a <= !aresetn;

    xpm_cdc_async_rst #(
        .DEST_SYNC_FF(4), .INIT_SYNC_FF(0), .RST_ACTIVE_HIGH(1)
    ) u_rst_c (
        .src_arst(rst_a), .dest_clk(adc_clk), .dest_arst(rst_c));

    // ================================================================ registers
    ad9215_capture_regs_pkg::ad9215_capture_regs__in_t  hwif_in;
    ad9215_capture_regs_pkg::ad9215_capture_regs__out_t hwif_out;

    ad9215_capture_regs u_regs (
        .clk            (aclk),
        .rst            (rst_a),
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

    // ================================================================ aclk control
    logic       cmd_valid_a, cmd_ready_a;
    cmd_t       cmd_a, cmd_c;
    logic       cmd_valid_c;
    live_cfg_t  live_a, live_c, live_q;
    logic       live_valid_c;
    logic       state_valid_a;
    logic [2:0] state_a;
    logic       evt_valid_a, evt_valid_c, evt_ready_c;
    evt_t       evt_a, evt_c;
    logic       lowz_fire_c, lowz_fire_a;

    logic                  ro_start, ro_abort, ro_busy, ro_done, ro_stats_valid;
    logic [DEPTH_LOG2-1:0] ro_start_addr;
    logic [31:0]           ro_n_samples, ro_pre_len, ro_ovr_cnt;
    logic [63:0]           ro_ts;
    logic [15:0]           ro_seq, ro_decim_factor;
    logic [5:0]            ro_afe;
    logic [1:0]            ro_decim_mode;
    logic [3:0]            ro_avg_log2;
    logic                  ro_auto_trig, ro_forced;
    logic signed [15:0]    ro_min, ro_max;
    logic signed [63:0]    ro_sum;

    ad9215_ctrl #(.DEPTH_LOG2(DEPTH_LOG2), .K_50OHM_ON(K_50OHM_ON)) u_ctrl (
        .clk             (aclk),
        .rst             (rst_a),
        .hwif_out        (hwif_out),
        .hwif_in         (hwif_in),
        .cmd_valid       (cmd_valid_a),
        .cmd             (cmd_a),
        .cmd_ready       (cmd_ready_a),
        .live_cfg        (live_a),
        .state_valid     (state_valid_a),
        .state_in        (state_a),
        .evt_valid       (evt_valid_a),
        .evt             (evt_a),
        .lowz_fire       (lowz_fire_a),
        .ro_start        (ro_start),
        .ro_abort        (ro_abort),
        .ro_busy         (ro_busy),
        .ro_done         (ro_done),
        .ro_start_addr   (ro_start_addr),
        .ro_n_samples    (ro_n_samples),
        .ro_pre_len      (ro_pre_len),
        .ro_ts           (ro_ts),
        .ro_seq          (ro_seq),
        .ro_afe          (ro_afe),
        .ro_decim_mode   (ro_decim_mode),
        .ro_decim_factor (ro_decim_factor),
        .ro_avg_log2     (ro_avg_log2),
        .ro_auto_trig    (ro_auto_trig),
        .ro_forced       (ro_forced),
        .ro_stats_valid  (ro_stats_valid),
        .ro_min          (ro_min),
        .ro_max          (ro_max),
        .ro_ovr_cnt      (ro_ovr_cnt),
        .irq             (irq),
        .gain_ctl        (gain_ctl),
        .k1k0            (k1k0),
        .k_50ohm         (k_50ohm),
        .k_acCplBar      (k_acCplBar),
        .adc_pdwn        (adc_pdwn)
    );

    // ================================================================ CDC
    ad9215_cdc_hs #(.WIDTH($bits(cmd_t))) u_cdc_cmd (
        .src_clk (aclk),    .src_rst (rst_a),
        .src_valid (cmd_valid_a), .src_data (cmd_a), .src_ready (cmd_ready_a),
        .dest_clk (adc_clk), .dest_valid (cmd_valid_c), .dest_data (cmd_c));

    logic live_ready_unused;
    ad9215_cdc_hs #(.WIDTH($bits(live_cfg_t))) u_cdc_live (
        .src_clk (aclk),    .src_rst (rst_a),
        .src_valid (1'b1), .src_data (live_a), .src_ready (live_ready_unused),
        .dest_clk (adc_clk), .dest_valid (live_valid_c), .dest_data (live_c));

    always_ff @(posedge adc_clk) begin
        if (rst_c) begin
            live_q            <= '0;
            live_q.offset_bin <= 1'b1;          // RDL reset value
            live_q.test_amplitude <= 12'd256;
            live_q.test_p2p   <= 11'd512;
            live_q.test_duty  <= 17'd32768;
            live_q.lowz_count <= 16'd64;
        end else if (live_valid_c) begin
            live_q <= live_c;
        end
    end

    acq_state_e state_c;
    logic [2:0] state_sent;
    logic       state_ready_c, state_send_c;
    assign state_send_c = (state_c != state_sent);
    always_ff @(posedge adc_clk) begin
        if (rst_c)                              state_sent <= ACQ_IDLE;
        else if (state_send_c && state_ready_c) state_sent <= state_c;
    end
    ad9215_cdc_hs #(.WIDTH(3)) u_cdc_state (
        .src_clk (adc_clk), .src_rst (rst_c),
        .src_valid (state_send_c), .src_data (state_c), .src_ready (state_ready_c),
        .dest_clk (aclk), .dest_valid (state_valid_a), .dest_data (state_a));

    ad9215_cdc_hs #(.WIDTH($bits(evt_t))) u_cdc_evt (
        .src_clk (adc_clk), .src_rst (rst_c),
        .src_valid (evt_valid_c), .src_data (evt_c), .src_ready (evt_ready_c),
        .dest_clk (aclk), .dest_valid (evt_valid_a), .dest_data (evt_a));

    xpm_cdc_pulse #(
        .DEST_SYNC_FF(4), .INIT_SYNC_FF(0), .REG_OUTPUT(1), .RST_USED(1), .SIM_ASSERT_CHK(0)
    ) u_cdc_lowz (
        .src_clk (adc_clk), .src_pulse (lowz_fire_c), .src_rst (rst_c),
        .dest_clk (aclk), .dest_pulse (lowz_fire_a), .dest_rst (rst_a));

    logic trig_in_c;
    xpm_cdc_single #(
        .DEST_SYNC_FF(3), .INIT_SYNC_FF(0), .SIM_ASSERT_CHK(0), .SRC_INPUT_REG(0)
    ) u_cdc_trig (
        .src_clk (1'b0), .src_in (trig_in), .dest_clk (adc_clk), .dest_out (trig_in_c));

    // ================================================================ adc_clk datapath
    logic signed [9:0] adc_code, tst_code;
    logic              adc_ovr, adc_raw_ovr, tst_ovr;

    ad9215_adc_if u_adc_if (
        .clk         (adc_clk),
        .rst         (rst_c),
        .adc_d       (adc_d),
        .adc_or      (adc_or),
        .adc_clk_out (adc_clk_out),
        .offset_bin  (live_q.offset_bin),
        .code        (adc_code),
        .ovr         (adc_ovr),
        .raw_ovr     (adc_raw_ovr)
    );

    ad9215_lowz_det u_lowz (
        .clk       (adc_clk),
        .rst       (rst_c),
        .en        (live_q.lowz_en),
        .threshold (live_q.lowz_count),
        .raw_ovr   (adc_raw_ovr),
        .fire      (lowz_fire_c)
    );

    ad9215_test_src u_test_src (
        .clk           (adc_clk),
        .rst           (rst_c),
        .pattern       (live_q.test_pattern),
        .phase_inc     (live_q.test_phase_inc),
        .amplitude     (live_q.test_amplitude),
        .offset        (live_q.test_offset),
        .constant_code (live_q.test_constant),
        .p2p           (live_q.test_p2p),
        .duty          (live_q.test_duty),
        .in_code       (adc_code),
        .in_ovr        (adc_ovr),
        .out_code      (tst_code),
        .out_ovr       (tst_ovr)
    );

    acq_cfg_t    cfg_c;
    logic        dsp_clear;
    logic        dec_valid, trig_hit;
    logic [15:0] dec_word;

    ad9215_decim u_decim (
        .clk            (adc_clk),
        .rst            (rst_c),
        .clear          (dsp_clear),
        .mode           (cfg_c.decim_mode),
        .decim_factor   (cfg_c.decim_factor),
        .avg_count_log2 (cfg_c.avg_count_log2),
        .in_code        (tst_code),
        .in_ovr         (tst_ovr),
        .out_valid      (dec_valid),
        .out_word       (dec_word)
    );

    ad9215_trigger u_trigger (
        .clk     (adc_clk),
        .rst     (rst_c),
        .clear   (dsp_clear),
        .source  (cfg_c.trig_source),
        .slope   (cfg_c.trig_slope),
        .level   (cfg_c.trig_level),
        .hyst    (cfg_c.trig_hyst),
        .s_valid (dec_valid),
        .s_word  (dec_word),
        .ext_in  (trig_in_c),
        .hit     (trig_hit)
    );

    logic                  wr_en;
    logic [DEPTH_LOG2-1:0] wr_addr;
    logic [15:0]           wr_data;

    ad9215_acq #(.DEPTH_LOG2(DEPTH_LOG2)) u_acq (
        .clk       (adc_clk),
        .rst       (rst_c),
        .cmd_valid (cmd_valid_c),
        .cmd       (cmd_c),
        .cfg_q     (cfg_c),
        .dsp_clear (dsp_clear),
        .s_valid   (dec_valid),
        .s_word    (dec_word),
        .trig_hit  (trig_hit),
        .wr_en     (wr_en),
        .wr_addr   (wr_addr),
        .wr_data   (wr_data),
        .state     (state_c),
        .evt_valid (evt_valid_c),
        .evt       (evt_c),
        .evt_ready (evt_ready_c)
    );

    // ================================================================ ring buffer
    logic                  rd_en, rd_regce;
    logic [DEPTH_LOG2-1:0] rd_addr;
    logic [15:0]           rd_data;

    xpm_memory_sdpram #(
        .ADDR_WIDTH_A            (DEPTH_LOG2),
        .ADDR_WIDTH_B            (DEPTH_LOG2),
        .AUTO_SLEEP_TIME         (0),
        .BYTE_WRITE_WIDTH_A      (16),
        .CASCADE_HEIGHT          (0),
        .CLOCKING_MODE           ("independent_clock"),
        .ECC_MODE                ("no_ecc"),
        .MEMORY_INIT_FILE        ("none"),
        .MEMORY_INIT_PARAM       ("0"),
        .MEMORY_OPTIMIZATION     ("true"),
        .MEMORY_PRIMITIVE        ("block"),
        .MEMORY_SIZE             (16 * (2**DEPTH_LOG2)),
        .MESSAGE_CONTROL         (0),
        .READ_DATA_WIDTH_B       (16),
        .READ_LATENCY_B          (2),
        .READ_RESET_VALUE_B      ("0"),
        .RST_MODE_A              ("SYNC"),
        .RST_MODE_B              ("SYNC"),
        .SIM_ASSERT_CHK          (0),
        .USE_EMBEDDED_CONSTRAINT (0),
        .USE_MEM_INIT            (0),
        .WAKEUP_TIME             ("disable_sleep"),
        .WRITE_DATA_WIDTH_A      (16),
        .WRITE_MODE_B            ("no_change")
    ) u_ring (
        .clka           (adc_clk),
        .ena            (wr_en),
        .wea            (wr_en),
        .addra          (wr_addr),
        .dina           (wr_data),
        .injectsbiterra (1'b0),
        .injectdbiterra (1'b0),
        .clkb           (aclk),
        .rstb           (1'b0),
        .enb            (rd_en),
        .regceb         (rd_regce),
        .addrb          (rd_addr),
        .doutb          (rd_data),
        .sbiterrb       (),
        .dbiterrb       (),
        .sleep          (1'b0)
    );

    // ================================================================ readout
    ad9215_readout #(.DEPTH_LOG2(DEPTH_LOG2)) u_readout (
        .clk           (aclk),
        .rst           (rst_a),
        .start         (ro_start),
        .abort         (ro_abort),
        .busy          (ro_busy),
        .done          (ro_done),
        .start_addr    (ro_start_addr),
        .n_samples     (ro_n_samples),
        .pre_len       (ro_pre_len),
        .ts            (ro_ts),
        .seq           (ro_seq),
        .afe           (ro_afe),
        .decim_mode    (ro_decim_mode),
        .decim_factor  (ro_decim_factor),
        .avg_log2      (ro_avg_log2),
        .auto_trig     (ro_auto_trig),
        .forced        (ro_forced),
        .stats_valid   (ro_stats_valid),
        .st_min        (ro_min),
        .st_max        (ro_max),
        .st_sum        (ro_sum),
        .st_ovr_cnt    (ro_ovr_cnt),
        .rd_en         (rd_en),
        .rd_regce      (rd_regce),
        .rd_addr       (rd_addr),
        .rd_data       (rd_data),
        .m_axis_tdata  (m_axis_tdata),
        .m_axis_tvalid (m_axis_tvalid),
        .m_axis_tready (m_axis_tready),
        .m_axis_tlast  (m_axis_tlast)
    );
endmodule
