// spi_master.sv: generic single-chip-select SPI master (full duplex, all four modes).
//
// One frame per accepted request (s_valid && s_ready):
//   s_data   bits to send, right-aligned: s_data[s_nbits-1] goes out first (MSB first)
//   s_nbits  frame length 1..MAX_BITS (0 acts as 1)
//   cpol / cpha / half_period / cs_gap are sampled with the request
// m_valid pulses for one cycle when CS rises; m_data holds the s_nbits bits read on
// MISO, right-aligned (first bit received in m_data[s_nbits-1]).
//
// Timing, in clk cycles (H = half_period, 0 acts as 1; G = cs_gap, 0 acts as 1):
//   CS falls on the clock edge after the request is accepted (T = 0); if CPOL differs
//   from the current SCK level, SCK first moves to CPOL and CS falls H cycles later
//   (SCK never changes together with CS)
//   SCK edge e (1..2N) at T = e*H; edge 1 is the leading edge (away from CPOL)
//   CS rises at T = (2N + 1)*H (one half period after the last SCK edge)
//   CS stays high G cycles (G of the frame just ended) before the next CS fall (back-to-back),
//   so a frame occupies (2N + 1)*H + G cycles.
//   CPHA 0: MOSI valid from CS fall, changes on trailing edges, MISO sampled on leading edges.
//   CPHA 1: MOSI changes on leading edges, MISO sampled on trailing edges.
// Pins: sclk / mosi / cs_n come from dedicated output flops (plain D copies of the internal
// state, no feedback, so they can be packed into the IOB: set IOB TRUE on the ports). They
// lag the internal state by one clk; all times above are at the pins. MISO is sampled one
// clk after the internal edge, i.e. on the clk edge where the pin SCK edge leaves the IOB,
// so the slave's clock-to-out + board round trip must fit in H clk periods; m_valid
// pulses with the pin CS rise. Tie miso to 0 for write-only devices.
`timescale 1ns / 1ps
module spi_master #(
    parameter int MAX_BITS = 32,
    parameter int DIV_W    = 8,
    parameter int GAP_W    = 8,
    localparam int NB_W    = $clog2(MAX_BITS + 1),
    localparam int CNT_W   = (DIV_W > GAP_W) ? DIV_W : GAP_W
) (
    input  logic                clk,
    input  logic                rst,           // synchronous, active high
    // configuration (sampled at the request)
    input  logic                cpol,
    input  logic                cpha,
    input  logic [DIV_W-1:0]    half_period,
    input  logic [GAP_W-1:0]    cs_gap,
    // request
    input  logic                s_valid,
    output logic                s_ready,
    input  logic [MAX_BITS-1:0] s_data,
    input  logic [NB_W-1:0]     s_nbits,
    // completion
    output logic                m_valid,
    output logic [MAX_BITS-1:0] m_data,
    output logic                busy,
    // pins
    output logic                sclk,
    output logic                mosi,
    output logic                cs_n,
    input  logic                miso
);
    typedef enum logic [2:0] {S_IDLE, S_XFER, S_TRAIL, S_GAP, S_LEAD} state_e;
    state_e state;

    logic [DIV_W-1:0]    half_l;
    logic [CNT_W-1:0]    cnt;
    logic [GAP_W-1:0]    gap_l;
    logic                cpha_l;
    logic [MAX_BITS-1:0] tx_sh, rx_sh;
    logic [NB_W:0]       edges_left;        // SCK edges still to make (2N .. 1)
    logic                lead_next;         // the next SCK edge is a leading edge
    logic                sclk_r, mosi_r, cs_n_r;   // internal state (feeds back into the FSM)
    logic                samp, done;          // MISO sample / frame end, one clk before the pins

    function automatic logic [DIV_W-1:0] at_least_1d(input logic [DIV_W-1:0] v);
        return (v == 0) ? DIV_W'(1) : v;
    endfunction
    function automatic logic [GAP_W-1:0] at_least_1g(input logic [GAP_W-1:0] v);
        return (v == 0) ? GAP_W'(1) : v;
    endfunction

    // accept in IDLE, or in the last GAP cycle (back-to-back frames: CS high exactly G cycles)
    assign s_ready = (state == S_IDLE) || (state == S_GAP && cnt == 1);
    assign busy    = (state != S_IDLE);

    always_ff @(posedge clk) begin
        samp <= 1'b0;
        done <= 1'b0;
        if (rst) begin
            state  <= S_IDLE;
            cs_n_r   <= 1'b1;
            sclk_r   <= 1'b0;
            mosi_r   <= 1'b0;
            cpha_l <= 1'b0;
            cnt    <= '0;
        end else begin
            if (s_valid && s_ready) begin
                logic [NB_W-1:0]     nb;
                logic [MAX_BITS-1:0] al;
                nb      = (s_nbits == 0) ? NB_W'(1) : (s_nbits > MAX_BITS ? NB_W'(MAX_BITS) : s_nbits);
                al      = s_data << (MAX_BITS - nb);       // left-align: first bit at the MSB
                half_l  <= at_least_1d(half_period);
                gap_l   <= at_least_1g(cs_gap);
                cnt     <= CNT_W'(at_least_1d(half_period));
                cpha_l  <= cpha;
                edges_left <= (NB_W + 1)'(2 * nb);
                lead_next  <= 1'b1;
                rx_sh   <= '0;
                if (sclk_r != cpol) begin
                    // CPOL changed: move SCK to the new idle level first, CS still high
                    sclk_r  <= cpol;
                    tx_sh <= al;
                    state <= S_LEAD;
                end else begin
                    cs_n_r <= 1'b0;
                    // CPHA 0: first bit valid at the CS fall; CPHA 1: put out on the first edge
                    if (!cpha) begin
                        mosi_r  <= al[MAX_BITS-1];
                        tx_sh <= al << 1;
                    end else begin
                        tx_sh <= al;
                    end
                    state <= S_XFER;
                end
            end else begin
                case (state)
                    S_IDLE: ;
                    S_LEAD: begin
                        if (cnt > 1) cnt <= cnt - 1;
                        else begin
                            cnt  <= CNT_W'(half_l);
                            cs_n_r <= 1'b0;
                            if (!cpha_l) begin
                                mosi_r  <= tx_sh[MAX_BITS-1];
                                tx_sh <= tx_sh << 1;
                            end
                            state <= S_XFER;
                        end
                    end
                    S_XFER: begin
                        if (cnt > 1) cnt <= cnt - 1;
                        else begin
                            cnt        <= CNT_W'(half_l);
                            sclk_r       <= ~sclk_r;
                            lead_next  <= ~lead_next;
                            edges_left <= edges_left - 1;
                            // sample on the leading edge (CPHA 0) or trailing edge (CPHA 1)
                            samp       <= (lead_next != cpha_l);
                            // shift out: CPHA 1 on leading edges; CPHA 0 on trailing edges
                            // except the last one (MOSI just holds after the last bit)
                            if ((cpha_l && lead_next) || (!cpha_l && !lead_next && edges_left > 1)) begin
                                mosi_r  <= tx_sh[MAX_BITS-1];
                                tx_sh <= tx_sh << 1;
                            end
                            if (edges_left == 1) state <= S_TRAIL;
                        end
                    end
                    S_TRAIL: begin
                        if (cnt > 1) cnt <= cnt - 1;
                        else begin
                            cs_n_r    <= 1'b1;
                            cnt     <= CNT_W'(gap_l);
                            done    <= 1'b1;
                            state   <= S_GAP;
                        end
                    end
                    S_GAP: begin
                        if (cnt > 1) cnt <= cnt - 1;
                        else state <= S_IDLE;
                    end
                endcase
            end
            // MISO: sampled on the clk edge where the pin SCK edge goes out (see header)
            if (samp) rx_sh <= {rx_sh[MAX_BITS-2:0], miso};
        end
    end

    // output flops (IOB) + completion, one clk after the internal state
    always_ff @(posedge clk) begin
        if (rst) begin
            sclk    <= 1'b0;
            mosi    <= 1'b0;
            cs_n    <= 1'b1;
            m_valid <= 1'b0;
            m_data  <= '0;
        end else begin
            sclk    <= sclk_r;
            mosi    <= mosi_r;
            cs_n    <= cs_n_r;
            m_valid <= done;
            if (done) m_data <= rx_sh;
        end
    end
endmodule
