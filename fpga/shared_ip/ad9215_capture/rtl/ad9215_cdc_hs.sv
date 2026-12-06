// ad9215_cdc_hs.sv: one-word-at-a-time bus crossing around xpm_cdc_handshake.
// Source: present src_data with src_valid; it is taken when src_ready (one cycle,
// src_valid & src_ready) and held internally until the destination has it.
// Destination: dest_valid pulses for one dest_clk cycle with dest_data
// (dest_data holds until the next word).
`timescale 1ns / 1ps
module ad9215_cdc_hs #(
    parameter int WIDTH = 8
) (
    input  logic             src_clk,
    input  logic             src_rst,
    input  logic             src_valid,
    input  logic [WIDTH-1:0] src_data,
    output logic             src_ready,
    input  logic             dest_clk,
    output logic             dest_valid,
    output logic [WIDTH-1:0] dest_data
);
    typedef enum logic [1:0] { S_IDLE, S_SEND, S_WAIT_LOW } st_e;
    st_e              st;
    logic [WIDTH-1:0] data_q;
    logic             src_send, src_rcv;

    assign src_ready = (st == S_IDLE);
    assign src_send  = (st == S_SEND);

    always_ff @(posedge src_clk) begin
        if (src_rst) begin
            st <= S_IDLE;
        end else begin
            unique case (st)
                S_IDLE:     if (src_valid) st <= S_SEND;
                S_SEND:     if (src_rcv)   st <= S_WAIT_LOW;
                S_WAIT_LOW: if (!src_rcv)  st <= S_IDLE;
                default:    st <= S_IDLE;
            endcase
        end
        if (st == S_IDLE && src_valid) data_q <= src_data;
    end

    xpm_cdc_handshake #(
        .DEST_EXT_HSK   (0),
        .DEST_SYNC_FF   (3),
        .INIT_SYNC_FF   (0),
        .SIM_ASSERT_CHK (0),
        .SRC_SYNC_FF    (3),
        .WIDTH          (WIDTH)
    ) u_hs (
        .src_clk  (src_clk),
        .src_in   (data_q),
        .src_send (src_send),
        .src_rcv  (src_rcv),
        .dest_clk (dest_clk),
        .dest_out (dest_data),
        .dest_req (dest_valid),
        .dest_ack (1'b0)
    );
endmodule
