// vid_blank_gate.v: force pixel data to black outside active video.
// The board ties the ADV7125 ~BLANK pin high, so the DAC outputs whatever is on the bus during
// blanking; v_axi4s_vid_out holds the last active pixel there (only updates on FIFO reads),
// which corrupts the monitor's black-level reference. vid_data and vid_active_video leave
// v_axi4s_vid_out registered on the same clock, so a combinational gate keeps them aligned.
`timescale 1ns / 1ps
module vid_blank_gate #(
    parameter DATA_WIDTH = 24
) (
    input  wire [DATA_WIDTH-1:0] vid_data_in,
    input  wire                  vid_active_video,
    output wire [DATA_WIDTH-1:0] vid_data_out
);
    assign vid_data_out = vid_active_video ? vid_data_in : {DATA_WIDTH{1'b0}};
endmodule
