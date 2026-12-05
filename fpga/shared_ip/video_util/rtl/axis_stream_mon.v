// axis_stream_mon.v: passive AXI4-Stream video monitor (debug). Taps tvalid/tready/tlast/tuser
// of a video stream (tuser = SOF, tlast = EOL) and reports per-frame statistics. Never drives
// the bus. All counters run on the stream clock; snapshots change once per frame and are read
// asynchronously by software (read twice, accept when equal).
//
// Per frame (between SOF beats; also latched after MAX_LINES lines if no SOF ever arrives):
//   line_min / line_max   beats per line (EOL to EOL), 16 bit, saturating
//   lines                 EOLs in the frame
//   starve                cycles inside a line with tvalid = 0 (source had no data)
//   bkpres                cycles with tvalid = 1 and tready = 0 (sink not ready)
//   sof_mid               SOF beats that arrived inside a line (not right after an EOL)
// frames: frames seen (increments on every snapshot caused by SOF).
//
// Output packing (to two dual-channel AXI GPIOs):
//   mon0_ch1 = {line_max[15:0], line_min[15:0]}    mon0_ch2 = {lines[15:0], frames[15:0]}
//   mon1_ch1 = starve[31:0]                         mon1_ch2 = {sof_mid[7:0], bkpres[31:8]}
`timescale 1ns / 1ps
module axis_stream_mon #(
    parameter MAX_LINES   = 4096,       // snapshot anyway after this many lines without SOF
    parameter TDATA_WIDTH = 24
) (
    (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 clk CLK" *)
    (* X_INTERFACE_PARAMETER = "ASSOCIATED_BUSIF mon, ASSOCIATED_RESET resetn" *)
    input  wire        clk,
    (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 resetn RST" *)
    (* X_INTERFACE_PARAMETER = "POLARITY ACTIVE_LOW" *)
    input  wire        resetn,
    // Monitor-mode AXIS interface: attaches to an existing VDMA -> vid_out connection in the BD
    // without becoming its endpoint. tdata is only there so the interface matches; unused.
    (* X_INTERFACE_MODE = "monitor" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 mon TDATA" *)
    input  wire [TDATA_WIDTH-1:0] tdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 mon TVALID" *)
    input  wire        tvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 mon TREADY" *)
    input  wire        tready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 mon TLAST" *)
    input  wire        tlast,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 mon TUSER" *)
    input  wire        tuser,
    output wire [31:0] mon0_ch1,
    output wire [31:0] mon0_ch2,
    output wire [31:0] mon1_ch1,
    output wire [31:0] mon1_ch2
);
    wire beat = tvalid & tready;
    wire sof  = beat & tuser;
    wire eol  = beat & tlast;

    // running (current frame)
    reg [15:0] beats;          // beats in the current line so far
    reg        in_line;        // a beat of the current line has been seen, EOL not yet
    reg [15:0] cur_min, cur_max, cur_lines;
    reg [31:0] cur_starve, cur_bkpres;
    reg [7:0]  cur_sof_mid;

    // snapshots (previous frame)
    reg [15:0] s_min, s_max, s_lines, s_frames;
    reg [31:0] s_starve, s_bkpres;
    reg [7:0]  s_sof_mid;

    wire [15:0] line_len   = (beats == 16'hFFFF) ? beats : beats + 16'd1;  // incl. the EOL beat
    wire        snap_nosof = eol & (cur_lines == MAX_LINES - 1);
    wire        snap       = sof | snap_nosof;

    always @(posedge clk) begin
        if (!resetn) begin
            beats <= 0; in_line <= 1'b0;
            cur_min <= 16'hFFFF; cur_max <= 0; cur_lines <= 0;
            cur_starve <= 0; cur_bkpres <= 0; cur_sof_mid <= 0;
            s_min <= 0; s_max <= 0; s_lines <= 0; s_frames <= 0;
            s_starve <= 0; s_bkpres <= 0; s_sof_mid <= 0;
        end else begin
            // stall counters (cycle based, saturating)
            if (in_line && !tvalid && cur_starve != 32'hFFFFFFFF) cur_starve <= cur_starve + 1;
            if (tvalid && !tready && cur_bkpres != 32'hFFFFFFFF) cur_bkpres <= cur_bkpres + 1;

            // line length
            if (eol) begin
                beats   <= 0;
                in_line <= 1'b0;
                if (line_len < cur_min) cur_min <= line_len;
                if (line_len > cur_max) cur_max <= line_len;
                if (cur_lines != 16'hFFFF) cur_lines <= cur_lines + 1;
            end else if (beat) begin
                if (beats != 16'hFFFF) beats <= beats + 1;
                in_line <= 1'b1;
            end

            if (sof && in_line && cur_sof_mid != 8'hFF) cur_sof_mid <= cur_sof_mid + 1;

            // frame snapshot: latch the frame that just ended, restart counters.
            // The SOF beat itself belongs to the new frame (it is also its first line beat).
            if (snap) begin
                s_min     <= cur_min;
                s_max     <= cur_max;
                s_lines   <= cur_lines;
                s_starve  <= cur_starve;
                s_bkpres  <= cur_bkpres;
                s_sof_mid <= cur_sof_mid;
                if (sof) s_frames <= s_frames + 1;
                cur_min     <= 16'hFFFF;
                cur_max     <= 0;
                cur_lines   <= 0;
                cur_starve  <= 0;
                cur_bkpres  <= 0;
                cur_sof_mid <= 0;
                if (sof && !eol) begin          // SOF beat starts line 0 of the new frame
                    beats   <= 16'd1;
                    in_line <= 1'b1;
                end
            end
        end
    end

    assign mon0_ch1 = {s_max, s_min};
    assign mon0_ch2 = {s_lines, s_frames};
    assign mon1_ch1 = s_starve;
    assign mon1_ch2 = {s_sof_mid, s_bkpres[31:8]};
endmodule
