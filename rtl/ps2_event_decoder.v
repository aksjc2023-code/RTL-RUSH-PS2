`resetall
`timescale 1ns / 1ps
`default_nettype none

//------------------------------------------------------------------------------
// Module      : ps2_event_decoder
// Description : Protocol-layer Scan Code Set 2 event decoder FSM.
//               Tracks F0 break prefixes, bonus E0 extended prefixes, and
//               E0-prefixed arrow keys (75=UP, 72=DOWN, 6B=LEFT, 74=RIGHT).
//               Clears all pending prefixes immediately on frame_error_i so
//               damaged frames never corrupt subsequent keystrokes.
// Standard    : IEEE 1364-2001 / Verilog-2005 (synthesizable)
//------------------------------------------------------------------------------
module ps2_event_decoder (
    input  wire       clk,
    input  wire       rst,
    input  wire       frame_valid_i,
    input  wire [7:0] frame_data_i,
    input  wire       frame_error_i,
    output wire       event_valid_o,
    output wire [7:0] scan_code_o,
    output wire       is_release_o,
    output wire       is_extended_o,
    output wire       is_arrow_o,
    output wire [1:0] arrow_dir_o,
    output wire       error_o
);

    //--------------------------------------------------------------------------
    // Local Parameters: FSM States, Scan Code Constants & Arrow Directions
    //--------------------------------------------------------------------------
    localparam [1:0] ST_NORMAL    = 2'd0;
    localparam [1:0] ST_BREAK     = 2'd1;
    localparam [1:0] ST_EXTENDED  = 2'd2;
    localparam [1:0] ST_EXT_BREAK = 2'd3;

    localparam [7:0] SC_BREAK       = 8'hF0;
    localparam [7:0] SC_EXTENDED    = 8'hE0;
    localparam [7:0] SC_ARROW_UP    = 8'h75;
    localparam [7:0] SC_ARROW_DOWN  = 8'h72;
    localparam [7:0] SC_ARROW_LEFT  = 8'h6B;
    localparam [7:0] SC_ARROW_RIGHT = 8'h74;

    localparam [1:0] DIR_UP    = 2'd0;
    localparam [1:0] DIR_DOWN  = 2'd1;
    localparam [1:0] DIR_LEFT  = 2'd2;
    localparam [1:0] DIR_RIGHT = 2'd3;

    //--------------------------------------------------------------------------
    // Internal Registers & Next-State Signals
    //--------------------------------------------------------------------------
    reg [1:0] state_reg       = ST_NORMAL;
    reg       event_valid_reg = 1'b0;
    reg [7:0] scan_code_reg   = 8'h00;
    reg       is_release_reg  = 1'b0;
    reg       is_extended_reg = 1'b0;
    reg       is_arrow_reg    = 1'b0;
    reg [1:0] arrow_dir_reg   = DIR_UP;
    reg       error_reg       = 1'b0;

    reg [1:0] state_next;
    reg       event_valid_next;
    reg [7:0] scan_code_next;
    reg       is_release_next;
    reg       is_extended_next;
    reg       is_arrow_next;
    reg [1:0] arrow_dir_next;
    reg       error_next;

    reg       is_arrow_match;
    reg [1:0] arrow_dir_match;

    //--------------------------------------------------------------------------
    // Combinational Arrow-Key Lookup Helper (Used Only When E0 Is Active)
    //--------------------------------------------------------------------------
    always @* begin
        is_arrow_match  = 1'b0;
        arrow_dir_match = DIR_UP;

        case (frame_data_i)
            SC_ARROW_UP: begin
                is_arrow_match  = 1'b1;
                arrow_dir_match = DIR_UP;
            end
            SC_ARROW_DOWN: begin
                is_arrow_match  = 1'b1;
                arrow_dir_match = DIR_DOWN;
            end
            SC_ARROW_LEFT: begin
                is_arrow_match  = 1'b1;
                arrow_dir_match = DIR_LEFT;
            end
            SC_ARROW_RIGHT: begin
                is_arrow_match  = 1'b1;
                arrow_dir_match = DIR_RIGHT;
            end
            default: begin
                is_arrow_match  = 1'b0;
                arrow_dir_match = DIR_UP;
            end
        endcase
    end

    //--------------------------------------------------------------------------
    // Combinational Next-State & Event Decode Logic (Zero Latches)
    //--------------------------------------------------------------------------
    always @* begin
        state_next       = state_reg;
        event_valid_next = 1'b0;
        scan_code_next   = scan_code_reg;
        is_release_next  = is_release_reg;
        is_extended_next = is_extended_reg;
        is_arrow_next    = is_arrow_reg;
        arrow_dir_next   = arrow_dir_reg;
        error_next       = 1'b0;

        if (frame_error_i) begin
            // Clear all pending prefixes on any frame error or mid-frame timeout
            state_next = ST_NORMAL;
            error_next = 1'b1;
        end else if (frame_valid_i) begin
            case (state_reg)
                ST_NORMAL: begin
                    if (frame_data_i == SC_BREAK) begin
                        state_next = ST_BREAK;
                    end else if (frame_data_i == SC_EXTENDED) begin
                        state_next = ST_EXTENDED;
                    end else begin
                        state_next       = ST_NORMAL;
                        event_valid_next = 1'b1;
                        scan_code_next   = frame_data_i;
                        is_release_next  = 1'b0;
                        is_extended_next = 1'b0;
                        is_arrow_next    = 1'b0;
                        arrow_dir_next   = DIR_UP;
                    end
                end

                ST_BREAK: begin
                    if (frame_data_i == SC_BREAK) begin
                        state_next = ST_BREAK;
                    end else if (frame_data_i == SC_EXTENDED) begin
                        state_next = ST_EXTENDED;
                    end else begin
                        state_next       = ST_NORMAL;
                        event_valid_next = 1'b1;
                        scan_code_next   = frame_data_i;
                        is_release_next  = 1'b1;
                        is_extended_next = 1'b0;
                        is_arrow_next    = 1'b0;
                        arrow_dir_next   = DIR_UP;
                    end
                end

                ST_EXTENDED: begin
                    if (frame_data_i == SC_BREAK) begin
                        state_next = ST_EXT_BREAK;
                    end else if (frame_data_i == SC_EXTENDED) begin
                        state_next = ST_EXTENDED;
                    end else begin
                        state_next       = ST_NORMAL;
                        event_valid_next = 1'b1;
                        scan_code_next   = frame_data_i;
                        is_release_next  = 1'b0;
                        is_extended_next = 1'b1;
                        is_arrow_next    = is_arrow_match;
                        arrow_dir_next   = arrow_dir_match;
                    end
                end

                ST_EXT_BREAK: begin
                    if (frame_data_i == SC_BREAK) begin
                        state_next = ST_EXT_BREAK;
                    end else if (frame_data_i == SC_EXTENDED) begin
                        state_next = ST_EXTENDED;
                    end else begin
                        state_next       = ST_NORMAL;
                        event_valid_next = 1'b1;
                        scan_code_next   = frame_data_i;
                        is_release_next  = 1'b1;
                        is_extended_next = 1'b1;
                        is_arrow_next    = is_arrow_match;
                        arrow_dir_next   = arrow_dir_match;
                    end
                end

                default: begin
                    state_next = ST_NORMAL;
                end
            endcase
        end
    end

    //--------------------------------------------------------------------------
    // Sequential Register Stage (Synchronous Active-High Reset First)
    //--------------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            state_reg       <= ST_NORMAL;
            event_valid_reg <= 1'b0;
            scan_code_reg   <= 8'h00;
            is_release_reg  <= 1'b0;
            is_extended_reg <= 1'b0;
            is_arrow_reg    <= 1'b0;
            arrow_dir_reg   <= DIR_UP;
            error_reg       <= 1'b0;
        end else begin
            state_reg       <= state_next;
            event_valid_reg <= event_valid_next;
            scan_code_reg   <= scan_code_next;
            is_release_reg  <= is_release_next;
            is_extended_reg <= is_extended_next;
            is_arrow_reg    <= is_arrow_next;
            arrow_dir_reg   <= arrow_dir_next;
            error_reg       <= error_next;
        end
    end

    //--------------------------------------------------------------------------
    // Output Assignments
    //--------------------------------------------------------------------------
    assign event_valid_o = event_valid_reg;
    assign scan_code_o   = scan_code_reg;
    assign is_release_o  = is_release_reg;
    assign is_extended_o = is_extended_reg;
    assign is_arrow_o    = is_arrow_reg;
    assign arrow_dir_o   = arrow_dir_reg;
    assign error_o       = error_reg;

endmodule

`resetall
