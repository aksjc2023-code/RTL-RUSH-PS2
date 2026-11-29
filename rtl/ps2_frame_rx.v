`resetall
`timescale 1ns / 1ps
`default_nettype none

//------------------------------------------------------------------------------
// Module      : ps2_frame_rx
// Description : Physical-layer 11-bit PS/2 frame deserializer and validator.
//               Captures Start (0), 8 Data bits (LSB first), Odd Parity, and
//               Stop (1) on synchronized falling-edge strobes. Validates the
//               completed frame in registered state ST_CHECK (Finalize-State
//               Invariant) and enforces a mid-frame bus-idle timeout watchdog.
// Standard    : IEEE 1364-2001 / Verilog-2005 (synthesizable)
//------------------------------------------------------------------------------
module ps2_frame_rx #(
    parameter TIMEOUT_WIDTH       = 16,
    parameter [TIMEOUT_WIDTH-1:0] IDLE_TIMEOUT_CYCLES = 16'd50000
) (
    input  wire       clk,
    input  wire       rst,
    input  wire       ps2_clk_fall_i,
    input  wire       ps2_data_sync_i,
    output wire       frame_valid_o,
    output wire [7:0] frame_data_o,
    output wire       frame_error_o
);

    //--------------------------------------------------------------------------
    // Local Parameters (3-State FSM & Width-Matched Timeout Constants)
    //--------------------------------------------------------------------------
    localparam [1:0] ST_IDLE  = 2'd0;
    localparam [1:0] ST_RECV  = 2'd1;
    localparam [1:0] ST_CHECK = 2'd2;

    localparam [TIMEOUT_WIDTH-1:0] TIMEOUT_ZERO = {TIMEOUT_WIDTH{1'b0}};
    localparam [TIMEOUT_WIDTH-1:0] TIMEOUT_ONE  = {{(TIMEOUT_WIDTH-1){1'b0}}, 1'b1};
    localparam [TIMEOUT_WIDTH-1:0] TIMEOUT_MAX  = IDLE_TIMEOUT_CYCLES - TIMEOUT_ONE;

    //--------------------------------------------------------------------------
    // Internal Registers & Next-State Signals
    //--------------------------------------------------------------------------
    reg [1:0]               state_reg        = ST_IDLE;
    reg [3:0]               bit_cnt_reg      = 4'd0;
    reg [10:0]              shift_reg_reg    = 11'd0;
    reg [TIMEOUT_WIDTH-1:0] timeout_cnt_reg  = TIMEOUT_ZERO;
    reg                     frame_valid_reg  = 1'b0;
    reg [7:0]               frame_data_reg   = 8'h00;
    reg                     frame_error_reg  = 1'b0;

    reg [1:0]               state_next;
    reg [3:0]               bit_cnt_next;
    reg [10:0]              shift_reg_next;
    reg [TIMEOUT_WIDTH-1:0] timeout_cnt_next;
    reg                     frame_valid_next;
    reg [7:0]               frame_data_next;
    reg                     frame_error_next;

    //--------------------------------------------------------------------------
    // Combinational Next-State & Validation Logic (Zero Latches)
    //--------------------------------------------------------------------------
    always @* begin
        state_next       = state_reg;
        bit_cnt_next     = bit_cnt_reg;
        shift_reg_next   = shift_reg_reg;
        timeout_cnt_next = timeout_cnt_reg;
        frame_valid_next = 1'b0;
        frame_data_next  = frame_data_reg;
        frame_error_next = 1'b0;

        case (state_reg)
            ST_IDLE: begin
                timeout_cnt_next = TIMEOUT_ZERO;
                if (ps2_clk_fall_i) begin
                    // Capture bit 0 even if corrupted to prevent bit-slip on remaining 10 clocks
                    shift_reg_next = {ps2_data_sync_i, shift_reg_reg[10:1]};
                    bit_cnt_next   = 4'd1;
                    state_next     = ST_RECV;
                end else begin
                    bit_cnt_next   = 4'd0;
                end
            end

            ST_RECV: begin
                if (ps2_clk_fall_i) begin
                    shift_reg_next   = {ps2_data_sync_i, shift_reg_reg[10:1]};
                    timeout_cnt_next = TIMEOUT_ZERO;
                    if (bit_cnt_reg == 4'd10) begin
                        bit_cnt_next = 4'd0;
                        state_next   = ST_CHECK;
                    end else begin
                        bit_cnt_next = bit_cnt_reg + 4'd1;
                    end
                end else begin
                    if (timeout_cnt_reg >= TIMEOUT_MAX) begin
                        frame_error_next = 1'b1;
                        bit_cnt_next     = 4'd0;
                        timeout_cnt_next = TIMEOUT_ZERO;
                        state_next       = ST_IDLE;
                    end else begin
                        timeout_cnt_next = timeout_cnt_reg + TIMEOUT_ONE;
                    end
                end
            end

            ST_CHECK: begin
                // Finalize-State Invariant: validate purely registered shift_reg_reg bits
                if ((shift_reg_reg[0] == 1'b0) &&
                    ((^shift_reg_reg[9:1]) == 1'b1) &&
                    (shift_reg_reg[10] == 1'b1)) begin
                    frame_valid_next = 1'b1;
                    frame_data_next  = shift_reg_reg[8:1];
                end else begin
                    frame_error_next = 1'b1;
                end
                bit_cnt_next     = 4'd0;
                timeout_cnt_next = TIMEOUT_ZERO;
                state_next       = ST_IDLE;
            end

            default: begin
                state_next       = ST_IDLE;
                bit_cnt_next     = 4'd0;
                timeout_cnt_next = TIMEOUT_ZERO;
            end
        endcase
    end

    //--------------------------------------------------------------------------
    // Sequential Register Stage (Synchronous Active-High Reset First)
    //--------------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            state_reg       <= ST_IDLE;
            bit_cnt_reg     <= 4'd0;
            shift_reg_reg   <= 11'd0;
            timeout_cnt_reg <= TIMEOUT_ZERO;
            frame_valid_reg <= 1'b0;
            frame_data_reg  <= 8'h00;
            frame_error_reg <= 1'b0;
        end else begin
            state_reg       <= state_next;
            bit_cnt_reg     <= bit_cnt_next;
            shift_reg_reg   <= shift_reg_next;
            timeout_cnt_reg <= timeout_cnt_next;
            frame_valid_reg <= frame_valid_next;
            frame_data_reg  <= frame_data_next;
            frame_error_reg <= frame_error_next;
        end
    end

    //--------------------------------------------------------------------------
    // Output Assignments
    //--------------------------------------------------------------------------
    assign frame_valid_o = frame_valid_reg;
    assign frame_data_o  = frame_data_reg;
    assign frame_error_o = frame_error_reg;

endmodule

`resetall
