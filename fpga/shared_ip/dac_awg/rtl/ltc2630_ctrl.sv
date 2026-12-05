// ltc2630_ctrl.sv: LTC2630 (SPI, write-only) driver: builds the 24-bit frames and
// decides which frame goes next; the bit timing is the generic spi_master
// (fpga/shared_ip/common/rtl/spi_master.sv), SPI mode 0.
//
// Frame (docs/ltc2630fg_dac.pdf, Fig. 2): {C3..C0, 4 x don't care, D11..D0, 4 x don't care},
// MSB first, SDI latched on SCK rising edges, command executed at the CS/LD rising edge.
// Commands used: 0011 write + update (powers up), 0100 power down, 0110 internal
// reference, 0111 VCC as reference.
//
// Frame priority, one per SPI slot:
//   1. reference select, when ref_vcc differs from the applied reference
//   2. power down, when pdown is set and not applied yet
//   3. the pending sample (upd_valid), unless pdown
//   4. the idle code, when idle_req, nothing pending, not pdown, and the DAC does not
//      already hold idle_code (after reset, power-down, or when idle_code changes)
// Pending slot: one sample. A new sample while one is still pending replaces it and
// pulses `overrun` (newest wins). Samples arriving while pdown is set are discarded.
// `sync` follows the tag of the last update frame, changed when that frame's CS/LD
// rises (= when the DAC output updates); idle frames carry tag 0.
`timescale 1ns / 1ps
module ltc2630_ctrl (
    input  logic        clk,
    input  logic        rst,
    // configuration
    input  logic        ref_vcc,
    input  logic        pdown,
    input  logic [7:0]  half_period,
    input  logic [7:0]  cs_gap,
    // samples
    input  logic        upd_valid,
    input  logic [11:0] upd_code,
    input  logic        upd_tag,
    input  logic        idle_req,
    input  logic [11:0] idle_code,
    // status
    output logic        pending,         // a sample is waiting for the SPI
    output logic        overrun,         // pulse: a pending sample was replaced
    output logic        frame_start,     // pulse: a frame was handed to the SPI master
    output logic        frame_done,      // pulse: CS/LD rose (command executed)
    output logic [3:0]  last_cmd,
    output logic [11:0] last_code,       // of the last update frame
    output logic        ref_vcc_applied,
    output logic        pdown_applied,
    output logic        spi_busy,
    output logic        sync,
    // pins
    output logic        dac_sck,
    output logic        dac_sdi,
    output logic        dac_cs_n
);
    localparam logic [3:0] CMD_WRITE_UPDATE = 4'b0011,
                           CMD_POWER_DOWN   = 4'b0100,
                           CMD_REF_INTERNAL = 4'b0110,
                           CMD_REF_VCC      = 4'b0111;

    logic        pend_valid, pend_tag;
    logic [11:0] pend_code;
    logic        held_valid;            // the DAC holds last_code (an update was sent since reset / power down)
    logic        inflight_tag, inflight_upd;

    // ------------------------------------------------------------ frame choice
    logic        go_ref, go_pd, go_smp, go_idle;
    logic        s_valid, s_ready;
    logic [3:0]  cmd;
    logic [11:0] code;
    always_comb begin
        go_ref  = (ref_vcc != ref_vcc_applied);
        go_pd   = !go_ref && pdown && !pdown_applied;
        go_smp  = !go_ref && !go_pd && !pdown && pend_valid;
        go_idle = !go_ref && !go_pd && !pdown && !pend_valid && idle_req &&
                  (!held_valid || last_code != idle_code);
        cmd  = go_ref ? (ref_vcc ? CMD_REF_VCC : CMD_REF_INTERNAL) :
               go_pd  ? CMD_POWER_DOWN : CMD_WRITE_UPDATE;
        code = go_smp ? pend_code : go_idle ? idle_code : 12'd0;
        s_valid = go_ref || go_pd || go_smp || go_idle;
    end
    wire accept = s_valid && s_ready;

    always_ff @(posedge clk) begin
        overrun     <= 1'b0;
        frame_start <= 1'b0;
        if (rst) begin
            pend_valid      <= 1'b0;
            pend_tag        <= 1'b0;
            pend_code       <= '0;
            held_valid      <= 1'b0;
            last_cmd        <= '0;
            last_code       <= '0;
            ref_vcc_applied <= 1'b0;     // LTC2630 power-on default: internal reference, so a
                                         // ref_vcc = 1 request sends 0111 first after reset
            pdown_applied   <= 1'b0;
            inflight_tag    <= 1'b0;
            inflight_upd    <= 1'b0;
            sync            <= 1'b0;
        end else begin
            // pending slot
            if (accept && go_smp) pend_valid <= 1'b0;
            if (upd_valid && !pdown) begin
                pend_valid <= 1'b1;
                pend_code  <= upd_code;
                pend_tag   <= upd_tag;
                if (pend_valid && !(accept && go_smp)) overrun <= 1'b1;
            end
            if (pdown) pend_valid <= 1'b0;
            // frame launch
            if (accept) begin
                frame_start  <= 1'b1;
                last_cmd     <= cmd;
                inflight_upd <= go_smp || go_idle;
                inflight_tag <= go_smp && pend_tag;
                if (go_ref) ref_vcc_applied <= ref_vcc;
                if (go_pd) begin
                    pdown_applied <= 1'b1;
                    held_valid    <= 1'b0;
                end
                if (go_smp || go_idle) begin
                    last_code     <= code;
                    held_valid    <= 1'b1;
                    pdown_applied <= 1'b0;
                end
            end
            if (frame_done && inflight_upd) sync <= inflight_tag;
        end
    end
    assign pending = pend_valid;

    // ------------------------------------------------------------ SPI (mode 0, 24 bits)
    spi_master #(.MAX_BITS(24), .DIV_W(8), .GAP_W(8)) u_spi (
        .clk         (clk),
        .rst         (rst),
        .cpol        (1'b0),
        .cpha        (1'b0),
        .half_period (half_period),
        .cs_gap      (cs_gap),
        .s_valid     (s_valid),
        .s_ready     (s_ready),
        .s_data      ({cmd, 4'h0, code, 4'h0}),
        .s_nbits     (5'd24),
        .m_valid     (frame_done),
        .m_data      (),
        .busy        (spi_busy),
        .sclk        (dac_sck),
        .mosi        (dac_sdi),
        .cs_n        (dac_cs_n),
        .miso        (1'b0)
    );
endmodule
