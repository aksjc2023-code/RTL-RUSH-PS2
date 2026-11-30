`resetall
`timescale 1ns / 1ps
`default_nettype none

//------------------------------------------------------------------------------
// Module      : ps2_keyboard_rx_top
// Description : Purely structural top-level PS/2 Scan Code Set 2 keyboard
//               receiver integrating CDC/edge detection (ps2_sync_edge),
//               11-bit frame reception/validation (ps2_frame_rx), and
//               protocol-level event decoding with bonus E0 arrow-key support
//               (ps2_event_decoder).
// Standard    : IEEE 1364-2001 / Verilog-2005 (synthesizable)
//------------------------------------------------------------------------------
module ps2_keyboard_rx_top #(
    parameter TIMEOUT_WIDTH       = 16,
    parameter [TIMEOUT_WIDTH-1:0] IDLE_TIMEOUT_CYCLES = 16'd50000
) (
    input  wire       clk,
    input  wire       rst,
    input  wire       ps2_clk_i,
    input  wire       ps2_data_i,
    output wire       event_valid_o,
    output wire [7:0] scan_code_o,
    output wire       is_release_o,
    output wire       is_extended_o,
    output wire       is_arrow_o,
    output wire [1:0] arrow_dir_o,
    output wire       error_o
);

    //--------------------------------------------------------------------------
    // Internal Interconnect Wires
    //--------------------------------------------------------------------------
    wire       ps2_clk_sync; // Synchronized clock (retained for debug/waveform visibility)
    wire       ps2_data_sync;
    wire       ps2_clk_fall;
    wire       frame_valid;
    wire [7:0] frame_data;
    wire       frame_error;

    //--------------------------------------------------------------------------
    // Stage 1: Input Synchronization (2-FF CDC) & Falling-Edge Detector
    //--------------------------------------------------------------------------
    ps2_sync_edge u_ps2_sync_edge (
        .clk             (clk),
        .rst             (rst),
        .ps2_clk_i       (ps2_clk_i),
        .ps2_data_i      (ps2_data_i),
        .ps2_clk_sync_o  (ps2_clk_sync),
        .ps2_data_sync_o (ps2_data_sync),
        .ps2_clk_fall_o  (ps2_clk_fall)
    );

    //--------------------------------------------------------------------------
    // Stage 2: 11-Bit Serial Frame Deserializer, Validator & Timeout Watchdog
    //--------------------------------------------------------------------------
    ps2_frame_rx #(
        .TIMEOUT_WIDTH       (TIMEOUT_WIDTH),
        .IDLE_TIMEOUT_CYCLES (IDLE_TIMEOUT_CYCLES)
    ) u_ps2_frame_rx (
        .clk             (clk),
        .rst             (rst),
        .ps2_clk_fall_i  (ps2_clk_fall),
        .ps2_data_sync_i (ps2_data_sync),
        .frame_valid_o   (frame_valid),
        .frame_data_o    (frame_data),
        .frame_error_o   (frame_error)
    );

    //--------------------------------------------------------------------------
    // Stage 3: Scan Code Set 2 Event Decoder (F0 Break + Bonus E0 Arrows)
    //--------------------------------------------------------------------------
    ps2_event_decoder u_ps2_event_decoder (
        .clk           (clk),
        .rst           (rst),
        .frame_valid_i (frame_valid),
        .frame_data_i  (frame_data),
        .frame_error_i (frame_error),
        .event_valid_o (event_valid_o),
        .scan_code_o   (scan_code_o),
        .is_release_o  (is_release_o),
        .is_extended_o (is_extended_o),
        .is_arrow_o    (is_arrow_o),
        .arrow_dir_o   (arrow_dir_o),
        .error_o       (error_o)
    );

endmodule

`resetall
