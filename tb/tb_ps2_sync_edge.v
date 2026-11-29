`resetall
`timescale 1ns / 1ps
`default_nettype none

//------------------------------------------------------------------------------
// Testbench   : tb_ps2_sync_edge
// Description : Self-checking unit testbench for ps2_sync_edge (Part 1).
//               Verifies reset/idle stability, falling-edge pulse width,
//               rising-edge immunity, simultaneous clock/data transitions,
//               an 11-bit Scan Code Set 2 frame (8'h1C), and reset recovery.
//------------------------------------------------------------------------------
module tb_ps2_sync_edge;

    localparam CLK_HALF_NS = 10;  // 50 MHz system clock (20 ns period)

    //--------------------------------------------------------------------------
    // Testbench Signals
    //--------------------------------------------------------------------------
    reg  clk        = 1'b0;
    reg  rst        = 1'b1;
    reg  ps2_clk_i  = 1'b1;
    reg  ps2_data_i = 1'b1;

    wire ps2_clk_sync_o;
    wire ps2_data_sync_o;
    wire ps2_clk_fall_o;

    integer pass_count       = 0;
    integer fail_count       = 0;
    integer fall_pulse_count = 0;

    reg        prev_fall_seen    = 1'b0;
    reg        last_sampled_clk  = 1'b1;
    reg        last_sampled_data = 1'b1;
    reg [10:0] captured_frame    = 11'd0;

    //--------------------------------------------------------------------------
    // Device Under Test (Explicit Named Port Association)
    //--------------------------------------------------------------------------
    ps2_sync_edge u_dut (
        .clk             (clk),
        .rst             (rst),
        .ps2_clk_i       (ps2_clk_i),
        .ps2_data_i      (ps2_data_i),
        .ps2_clk_sync_o  (ps2_clk_sync_o),
        .ps2_data_sync_o (ps2_data_sync_o),
        .ps2_clk_fall_o  (ps2_clk_fall_o)
    );

    //--------------------------------------------------------------------------
    // 50 MHz System Clock Generator
    //--------------------------------------------------------------------------
    always #CLK_HALF_NS clk = ~clk;

    //--------------------------------------------------------------------------
    // Synchronous Edge Monitor & Single-Cycle Pulse Width Checker
    //--------------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            prev_fall_seen = 1'b0;
        end else begin
            if (ps2_clk_fall_o && prev_fall_seen) begin
                $display("[FAIL] t=%0t ps2_clk_fall_o stayed HIGH > 1 cycle", $time);
                fail_count = fail_count + 1;
            end
            if (ps2_clk_fall_o) begin
                fall_pulse_count  = fall_pulse_count + 1;
                last_sampled_clk  = ps2_clk_sync_o;
                last_sampled_data = ps2_data_sync_o;
                captured_frame    = {ps2_data_sync_o, captured_frame[10:1]};
                $display("[MON ] t=%0t fall_pulse=%0d sync_clk=%b sync_data=%b",
                         $time, fall_pulse_count, ps2_clk_sync_o, ps2_data_sync_o);
            end
            prev_fall_seen = ps2_clk_fall_o;
        end
    end

    //--------------------------------------------------------------------------
    // Helper Task: Check Boolean Condition
    //--------------------------------------------------------------------------
    task check_cond;
        input cond;
        input [8*80-1:0] label;
        begin
            if (cond) begin
                $display("[PASS] %0s", label);
                pass_count = pass_count + 1;
            end else begin
                $display("[FAIL] %0s (t=%0t)", label, $time);
                fail_count = fail_count + 1;
            end
        end
    endtask

    //--------------------------------------------------------------------------
    // Helper Task: Drive One Asynchronous PS/2 Bit (Setup -> Fall -> Hold -> Rise)
    //--------------------------------------------------------------------------
    task send_ps2_bit;
        input bit_val;
        begin
            ps2_data_i = bit_val;
            repeat (3) @(posedge clk);
            #7;
            ps2_clk_i = 1'b0;
            repeat (6) @(posedge clk);
            #7;
            ps2_clk_i = 1'b1;
            repeat (3) @(posedge clk);
        end
    endtask

    //--------------------------------------------------------------------------
    // Main Test Stimulus Sequence
    //--------------------------------------------------------------------------
    integer bit_idx;
    reg [10:0] frame_1c;

    initial begin
        $dumpfile("logs/tb_ps2_sync_edge.vcd");
        $dumpvars(0, tb_ps2_sync_edge);

        $display("============================================================");
        $display("  Part 1 Unit Testbench: ps2_sync_edge");
        $display("============================================================");

        // ---------------------------------------------------------------------
        // Test 1: Reset & Idle-High Stability
        // ---------------------------------------------------------------------
        ps2_clk_i  = 1'b1;
        ps2_data_i = 1'b1;
        rst        = 1'b1;
        repeat (3) @(posedge clk);
        #1;
        rst = 1'b0;
        repeat (6) @(posedge clk);
        check_cond((ps2_clk_sync_o === 1'b1) &&
                   (ps2_data_sync_o === 1'b1) &&
                   (ps2_clk_fall_o === 1'b0) &&
                   (fall_pulse_count == 0),
                   "Test 1: Reset and idle-HIGH stability (no spurious fall pulses)");

        // ---------------------------------------------------------------------
        // Test 2: Single Falling Edge (Data=0, Data=1) & Rising-Edge Immunity
        // ---------------------------------------------------------------------
        fall_pulse_count = 0;
        ps2_data_i = 1'b0;
        @(posedge clk);
        #7;
        ps2_clk_i = 1'b0;
        repeat (4) @(posedge clk);
        check_cond((fall_pulse_count == 1) &&
                   (last_sampled_clk === 1'b0) &&
                   (last_sampled_data === 1'b0),
                   "Test 2a: Single fall pulse with sync_clk=0 and sync_data=0");

        // Return ps2_clk_i HIGH -> must NOT trigger fall pulse
        @(posedge clk);
        #7;
        ps2_clk_i = 1'b1;
        repeat (4) @(posedge clk);
        check_cond((fall_pulse_count == 1) && (ps2_clk_sync_o === 1'b1),
                   "Test 2b: Rising edge produces 0 fall pulses and sync_clk=1");

        // Second pulse with ps2_data_i=1
        fall_pulse_count = 0;
        ps2_data_i = 1'b1;
        @(posedge clk);
        #7;
        ps2_clk_i = 1'b0;
        repeat (4) @(posedge clk);
        check_cond((fall_pulse_count == 1) &&
                   (last_sampled_clk === 1'b0) &&
                   (last_sampled_data === 1'b1),
                   "Test 2c: Single fall pulse with sync_clk=0 and sync_data=1");

        @(posedge clk);
        #7;
        ps2_clk_i = 1'b1;
        repeat (4) @(posedge clk);
        check_cond((fall_pulse_count == 1) && (ps2_clk_sync_o === 1'b1),
                   "Test 2d: Second rising edge produces 0 fall pulses");

        // ---------------------------------------------------------------------
        // Test 3: Simultaneous Async Clock-Fall & Data Transition (1 -> 0)
        // ---------------------------------------------------------------------
        fall_pulse_count = 0;
        ps2_data_i = 1'b1;
        ps2_clk_i  = 1'b1;
        repeat (4) @(posedge clk);
        @(posedge clk);
        #5;
        ps2_clk_i  = 1'b0;
        ps2_data_i = 1'b0;
        repeat (5) @(posedge clk);
        check_cond((fall_pulse_count == 1) &&
                   (last_sampled_clk === 1'b0) &&
                   (last_sampled_data === 1'b0),
                   "Test 3: Simultaneous async clock/data transition stays aligned");

        // Return bus to idle HIGH
        @(posedge clk);
        #5;
        ps2_clk_i  = 1'b1;
        ps2_data_i = 1'b1;
        repeat (4) @(posedge clk);

        // ---------------------------------------------------------------------
        // Test 4: Complete 11-Bit PS/2 Frame Stream (8'h1C = Key 'A' Press)
        // Frame format MSB..LSB: {stop=1, odd_parity=0, data=8'h1C, start=0}
        // 8'h1C = 8'b0001_1100 (three 1s -> odd parity bit = 0)
        // ---------------------------------------------------------------------
        fall_pulse_count = 0;
        captured_frame   = 11'd0;
        frame_1c         = 11'b1_0_00011100_0;
        for (bit_idx = 0; bit_idx < 11; bit_idx = bit_idx + 1) begin
            send_ps2_bit(frame_1c[bit_idx]);
        end
        repeat (4) @(posedge clk);
        check_cond((fall_pulse_count == 11) && (captured_frame === frame_1c),
                   "Test 4: Full 11-bit frame 8'h1C captured accurately (11 pulses)");

        // ---------------------------------------------------------------------
        // Test 5: Synchronous Reset Recovery After Active Low Signals
        // ---------------------------------------------------------------------
        ps2_clk_i  = 1'b0;
        ps2_data_i = 1'b0;
        repeat (4) @(posedge clk);
        ps2_clk_i        = 1'b1;
        ps2_data_i       = 1'b1;
        fall_pulse_count = 0;
        rst              = 1'b1;
        repeat (2) @(posedge clk);
        #1;
        rst = 1'b0;
        repeat (5) @(posedge clk);
        check_cond((ps2_clk_sync_o === 1'b1) &&
                   (ps2_data_sync_o === 1'b1) &&
                   (ps2_clk_fall_o === 1'b0) &&
                   (fall_pulse_count == 0),
                   "Test 5: Synchronous reset restores idle-HIGH cleanly");

        $display("============================================================");
        $display("  Summary: Passed=%0d, Failed=%0d", pass_count, fail_count);
        if (fail_count == 0) begin
            $display("  ALL TESTS PASSED");
        end else begin
            $display("  TESTS FAILED (%0d failures)", fail_count);
        end
        $display("============================================================");
        $finish;
    end

endmodule

`resetall
