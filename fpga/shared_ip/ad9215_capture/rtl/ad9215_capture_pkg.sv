// ad9215_capture_pkg.sv: shared types and constants for ad9215_capture.
`timescale 1ns / 1ps
package ad9215_capture_pkg;

    typedef enum logic [1:0] {
        DECIM_SAMPLE = 2'd0,    // last sample of each DECIM_FACTOR window
        DECIM_AVG    = 2'd1,    // mean of 2^AVG_COUNT_LOG2 samples
        DECIM_PEAK   = 2'd2     // (min, max) pair per DECIM_FACTOR window
    } decim_mode_e;             // 3 is reserved (ARM rejected with ERR_STATUS.DECIM_CFG)

    typedef enum logic [2:0] {
        ACQ_IDLE             = 3'd0,
        ACQ_FILL             = 3'd1, // writing pre-trigger history, triggers ignored
        ACQ_WAIT_FOR_TRIGGER = 3'd2, // writing into the ring, waiting for a trigger
        ACQ_POST             = 3'd3, // writing post-trigger samples
        ACQ_DONE             = 3'd4  // record frozen in BRAM; readout, then auto-return to
                                     // IDLE (or FILL if CONTINUOUS) after TLAST, no SW release
    } acq_state_e;

    // aclk -> adc_clk commands. CMD_RELEASE is internal (sent by the readout after
    // TLAST, never by software): DONE -> IDLE. CMD_ARM is also accepted in DONE
    // (continuous mode: release + re-arm in one command).
    typedef enum logic [1:0] {
        CMD_ARM     = 2'd0,
        CMD_ABORT   = 2'd1,
        CMD_FORCE   = 2'd2,
        CMD_RELEASE = 2'd3
    } cmd_e;

    localparam logic [1:0] TRIG_SRC_LEVEL = 2'd0;
    localparam logic [1:0] TRIG_SRC_EXT   = 2'd1;
    localparam logic [1:0] TRIG_SRC_SW    = 2'd2;

    localparam logic [1:0] SLOPE_RISE   = 2'd0;
    localparam logic [1:0] SLOPE_FALL   = 2'd1;
    localparam logic [1:0] SLOPE_EITHER = 2'd2;

    // TEST_CTRL.PATTERN_SELECT
    localparam logic [3:0] TEST_PAT_ADC      = 4'd0;
    localparam logic [3:0] TEST_PAT_CONSTANT = 4'd1;
    localparam logic [3:0] TEST_PAT_RAMP     = 4'd2;
    localparam logic [3:0] TEST_PAT_SAWTOOTH = 4'd3;
    localparam logic [3:0] TEST_PAT_SQUARE   = 4'd4;
    localparam logic [3:0] TEST_PAT_TRIANGLE = 4'd5;
    localparam logic [3:0] TEST_PAT_SINE     = 4'd6;
    localparam logic [3:0] TEST_PAT_PRBS     = 4'd7;
    localparam logic [3:0] TEST_PAT_SQUARE_DUTY = 4'd8;   // waveform generator (TEST_P2P)
    localparam logic [3:0] TEST_PAT_TRIANGLE_P2P = 4'd9;
    localparam logic [3:0] TEST_PAT_SINE_LUT  = 4'd10;
    localparam int SINE_LUT_LATENCY = 3;                   // ad9215_sine_lut, phase -> sine

    localparam int HDR_WORDS = 16;  // 32-byte record header in 16-bit AXIS words
    localparam int TRL_WORDS = 12;  // 24-byte record trailer (statistics, status)

    // Acquisition config, snapshotted in the aclk domain and sent with CMD_ARM.
    typedef struct packed {
        logic [31:0]        pre_len;
        logic [31:0]        post_len;
        logic [31:0]        holdoff;
        logic [31:0]        auto_timeout;
        logic               auto_en;
        logic [1:0]         decim_mode;
        logic [3:0]         avg_count_log2;
        logic [15:0]        decim_factor;
        logic [1:0]         trig_source;
        logic [1:0]         trig_slope;
        logic signed [15:0] trig_level;
        logic [15:0]        trig_hyst;
    } acq_cfg_t;

    // aclk -> adc_clk command (one xpm_cdc_handshake channel, so commands stay ordered)
    typedef struct packed {
        cmd_e       cmd;
        logic [3:0] seq;        // acquisition id, echoed in events
        acq_cfg_t   cfg;        // valid with CMD_ARM
    } cmd_t;

    // adc_clk -> aclk event (record statistics are computed on aclk, see ad9215_readout)
    typedef struct packed {
        logic        is_done;   // 0: trigger occurred, 1: record complete (ring frozen)
        logic [3:0]  seq;
        logic [31:0] start_addr;// ring address of the first record sample
        logic [63:0] ts;        // adc_clk cycle of the trigger sample
        logic        auto_trig;
        logic        forced;
    } evt_t;

    // Live (not per-record) adc_clk config, re-sent continuously over a handshake.
    typedef struct packed {
        logic               offset_bin;
        logic [3:0]         test_pattern;
        logic [31:0]        test_phase_inc;
        logic [11:0]        test_amplitude;
        logic signed [11:0] test_offset;
        logic signed [9:0]  test_constant;
        logic [10:0]        test_p2p;
        logic [16:0]        test_duty;
        logic               lowz_en;
        logic [15:0]        lowz_count;
    } live_cfg_t;

endpackage
