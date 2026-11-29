`resetall
`timescale 1ns / 1ps
`default_nettype none

//------------------------------------------------------------------------------
// Module      : ps2_sync_edge
// Description : 2-flip-flop clock domain crossing (CDC) synchronizers for
//               asynchronous PS/2 clock and data lines, plus a 1-cycle
//               falling-edge pulse detector on the synchronized PS/2 clock.
//               All synchronizer flip-flops reset to 1'b1 to match PS/2 idle
//               HIGH levels and avoid spurious edges after reset release.
// Standard    : IEEE 1364-2001 / Verilog-2005 (synthesizable)
//------------------------------------------------------------------------------
module ps2_sync_edge (
    input  wire clk,
    input  wire rst,
    input  wire ps2_clk_i,
    input  wire ps2_data_i,
    output wire ps2_clk_sync_o,
    output wire ps2_data_sync_o,
    output wire ps2_clk_fall_o
);

    //--------------------------------------------------------------------------
    // Internal Registers & Next-State Wires (Reset/Init HIGH to match idle bus)
    //--------------------------------------------------------------------------
    reg ps2_clk_sync1_reg  = 1'b1;
    reg ps2_clk_sync2_reg  = 1'b1;
    reg ps2_clk_prev_reg   = 1'b1;
    reg ps2_data_sync1_reg = 1'b1;
    reg ps2_data_sync2_reg = 1'b1;

    reg ps2_clk_sync1_next;
    reg ps2_clk_sync2_next;
    reg ps2_clk_prev_next;
    reg ps2_data_sync1_next;
    reg ps2_data_sync2_next;

    //--------------------------------------------------------------------------
    // Combinational Next-State Logic (2-FF CDC Shift Chains + Edge Delay)
    //--------------------------------------------------------------------------
    always @* begin
        ps2_clk_sync1_next  = ps2_clk_i;
        ps2_clk_sync2_next  = ps2_clk_sync1_reg;
        ps2_clk_prev_next   = ps2_clk_sync2_reg;
        ps2_data_sync1_next = ps2_data_i;
        ps2_data_sync2_next = ps2_data_sync1_reg;
    end

    //--------------------------------------------------------------------------
    // Sequential Flip-Flop Stage (Synchronous Active-High Reset First)
    //--------------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            ps2_clk_sync1_reg  <= 1'b1;
            ps2_clk_sync2_reg  <= 1'b1;
            ps2_clk_prev_reg   <= 1'b1;
            ps2_data_sync1_reg <= 1'b1;
            ps2_data_sync2_reg <= 1'b1;
        end else begin
            ps2_clk_sync1_reg  <= ps2_clk_sync1_next;
            ps2_clk_sync2_reg  <= ps2_clk_sync2_next;
            ps2_clk_prev_reg   <= ps2_clk_prev_next;
            ps2_data_sync1_reg <= ps2_data_sync1_next;
            ps2_data_sync2_reg <= ps2_data_sync2_next;
        end
    end

    //--------------------------------------------------------------------------
    // Output Assignments
    //--------------------------------------------------------------------------
    assign ps2_clk_sync_o  = ps2_clk_sync2_reg;
    assign ps2_data_sync_o = ps2_data_sync2_reg;
    assign ps2_clk_fall_o  = ps2_clk_prev_reg & (~ps2_clk_sync2_reg);

endmodule

`resetall
