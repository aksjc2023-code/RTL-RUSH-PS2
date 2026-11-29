`resetall
`timescale 1ns / 1ps
`default_nettype none

//------------------------------------------------------------------------------
// Testbench   : tb_ps2_frame_rx
// Description : Self-checking unit testbench for ps2_frame_rx (Part 2).
//               Verifies valid 11-bit frames (1C, F0, E0, 75), bad start bit,
//               bad odd parity, bad stop bit, mid-frame idle timeout, recovery
//               without reset after every error, and synchronous reset abort.
//------------------------------------------------------------------------------
module tb_ps2_frame_rx;

    localparam CLK_HALF_NS        = 10;
    localparam TB_TIMEOUT_WIDTH   = 16;
    localparam [15:0] TB_TIMEOUT  = 16'd40;

    //--------------------------------------------------------------------------
    // Testbench Signals
    //--------------------------------------------------------------------------
    reg        clk             = 1'b0;
    reg        rst             = 1'b1;
    reg        ps2_clk_fall_i  = 1'b0;
    reg        ps2_data_sync_i = 1'b1;

    wire       frame_valid_o;
    wire [7:0] frame_data_o;
    wire       frame_error_o;

    integer    pass_count      = 0;
    integer    fail_count      = 0;
    integer    valid_cnt       = 0;
    integer    error_cnt       = 0;
    reg  [7:0] last_valid_data = 8'h00;

    reg        prev_valid_seen = 1'b0;
    reg        prev_error_seen = 1'b0;

    //--------------------------------------------------------------------------
    // Device Under Test (Override Timeout for Fast Unit Verification)
    //--------------------------------------------------------------------------
    ps2_frame_rx #(
        .TIMEOUT_WIDTH       (TB_TIMEOUT_WIDTH),
        .IDLE_TIMEOUT_CYCLES (TB_TIMEOUT)
    ) u_dut (
        .clk             (clk),
        .rst             (rst),
        .ps2_clk_fall_i  (ps2_clk_fall_i),
        .ps2_data_sync_i (ps2_data_sync_i),
        .frame_valid_o   (frame_valid_o),
        .frame_data_o    (frame_data_o),
        .frame_error_o   (frame_error_o)
    );

    //--------------------------------------------------------------------------
    // 50 MHz System Clock
    //--------------------------------------------------------------------------
    always #CLK_HALF_NS clk = ~clk;

    //--------------------------------------------------------------------------
    // Synchronous Output Monitor & 1-Cycle Pulse Width Checker
    //--------------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            prev_valid_seen = 1'b0;
            prev_error_seen = 1'b0;
        end else begin
            if (frame_valid_o && prev_valid_seen) begin
                $display("[FAIL] t=%0t frame_valid_o stayed HIGH > 1 cycle", $time);
                fail_count = fail_count + 1;
            end
            if (frame_error_o && prev_error_seen) begin
                $display("[FAIL] t=%0t frame_error_o stayed HIGH > 1 cycle", $time);
                fail_count = fail_count + 1;
            end
            if (frame_valid_o && frame_error_o) begin
                $display("[FAIL] t=%0t frame_valid_o and frame_error_o asserted together", $time);
                fail_count = fail_count + 1;
            end
            if (frame_valid_o) begin
                valid_cnt       = valid_cnt + 1;
                last_valid_data = frame_data_o;
                $display("[MON ] t=%0t VALID frame #%0d data=0x%02h", $time, valid_cnt, frame_data_o);
            end
            if (frame_error_o) begin
                error_cnt = error_cnt + 1;
                $display("[MON ] t=%0t ERROR pulse #%0d", $time, error_cnt);
            end
            prev_valid_seen = frame_valid_o;
            prev_error_seen = frame_error_o;
        end
    end

    //--------------------------------------------------------------------------
    // Helper Task: Check Condition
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
    // Helper Task: Pulse One Synchronized Falling-Edge Bit (>= 3 clk spacing)
    //--------------------------------------------------------------------------
    task drive_sync_bit;
        input bit_val;
        begin
            @(negedge clk);
            ps2_data_sync_i = bit_val;
            ps2_clk_fall_i  = 1'b1;
            @(posedge clk);
            @(negedge clk);
            ps2_clk_fall_i  = 1'b0;
            repeat (2) @(posedge clk);
        end
    endtask

    //--------------------------------------------------------------------------
    // Helper Task: Send an 11-Bit PS/2 Frame with Optional Fault Injection
    //--------------------------------------------------------------------------
    task drive_ps2_frame;
        input [7:0] data_byte;
        input       bad_start;
        input       bad_parity;
        input       bad_stop;
        integer     i;
        reg         odd_par;
        begin
            odd_par = ~(^data_byte);
            if (bad_parity) begin
                odd_par = ~odd_par;
            end

            // Bit 0: Start bit (normally 0)
            drive_sync_bit(bad_start ? 1'b1 : 1'b0);

            // Bits 1..8: 8 Data bits, LSB first
            for (i = 0; i < 8; i = i + 1) begin
                drive_sync_bit(data_byte[i]);
            end

            // Bit 9: Odd parity bit
            drive_sync_bit(odd_par);

            // Bit 10: Stop bit (normally 1)
            drive_sync_bit(bad_stop ? 1'b0 : 1'b1);

            // Wait 3 cycles for ST_CHECK finalize + output pulse
            repeat (3) @(posedge clk);
        end
    endtask

    //--------------------------------------------------------------------------
    // Main Test Sequence
    //--------------------------------------------------------------------------
    integer v_before;
    integer e_before;

    initial begin
        $dumpfile("logs/tb_ps2_frame_rx.vcd");
        $dumpvars(0, tb_ps2_frame_rx);

        $display("============================================================");
        $display("  Part 2 Unit Testbench: ps2_frame_rx");
        $display("============================================================");

        // Test 1: Reset defaults
        repeat (4) @(posedge clk);
        check_cond((frame_valid_o == 1'b0) && (frame_error_o == 1'b0) && (frame_data_o == 8'h00),
                   "Test 1: Reset outputs idle LOW and data=0x00");
        @(negedge clk);
        rst = 1'b0;
        repeat (3) @(posedge clk);

        // Test 2: Valid frames (1C, F0, E0, 75)
        v_before = valid_cnt;
        e_before = error_cnt;
        drive_ps2_frame(8'h1C, 1'b0, 1'b0, 1'b0);
        check_cond((valid_cnt == v_before + 1) && (error_cnt == e_before) && (last_valid_data == 8'h1C),
                   "Test 2a: Valid 0x1C decoded accurately");

        drive_ps2_frame(8'hF0, 1'b0, 1'b0, 1'b0);
        check_cond((valid_cnt == v_before + 2) && (error_cnt == e_before) && (last_valid_data == 8'hF0),
                   "Test 2b: Valid 0xF0 decoded accurately");

        drive_ps2_frame(8'hE0, 1'b0, 1'b0, 1'b0);
        check_cond((valid_cnt == v_before + 3) && (error_cnt == e_before) && (last_valid_data == 8'hE0),
                   "Test 2c: Valid 0xE0 decoded accurately");

        drive_ps2_frame(8'h75, 1'b0, 1'b0, 1'b0);
        check_cond((valid_cnt == v_before + 4) && (error_cnt == e_before) && (last_valid_data == 8'h75),
                   "Test 2d: Valid 0x75 decoded accurately");

        // Test 3: Bad start bit + immediate recovery without reset
        v_before = valid_cnt;
        e_before = error_cnt;
        drive_ps2_frame(8'hAA, 1'b1, 1'b0, 1'b0);
        check_cond((valid_cnt == v_before) && (error_cnt == e_before + 1),
                   "Test 3a: Bad start bit triggers 1 error and 0 valid events");

        drive_ps2_frame(8'h1C, 1'b0, 1'b0, 1'b0);
        check_cond((valid_cnt == v_before + 1) && (error_cnt == e_before + 1) && (last_valid_data == 8'h1C),
                   "Test 3b: Clean recovery (0x1C) after bad start bit without reset");

        // Test 4: Bad odd parity + immediate recovery without reset
        v_before = valid_cnt;
        e_before = error_cnt;
        drive_ps2_frame(8'h55, 1'b0, 1'b1, 1'b0);
        check_cond((valid_cnt == v_before) && (error_cnt == e_before + 1),
                   "Test 4a: Bad odd parity triggers 1 error and 0 valid events");

        drive_ps2_frame(8'h72, 1'b0, 1'b0, 1'b0);
        check_cond((valid_cnt == v_before + 1) && (error_cnt == e_before + 1) && (last_valid_data == 8'h72),
                   "Test 4b: Clean recovery (0x72) after bad parity without reset");

        // Test 5: Bad stop bit + immediate recovery without reset
        v_before = valid_cnt;
        e_before = error_cnt;
        drive_ps2_frame(8'h6B, 1'b0, 1'b0, 1'b1);
        check_cond((valid_cnt == v_before) && (error_cnt == e_before + 1),
                   "Test 5a: Bad stop bit triggers 1 error and 0 valid events");

        drive_ps2_frame(8'h74, 1'b0, 1'b0, 1'b0);
        check_cond((valid_cnt == v_before + 1) && (error_cnt == e_before + 1) && (last_valid_data == 8'h74),
                   "Test 5b: Clean recovery (0x74) after bad stop bit without reset");

        // Test 6: Mid-frame bus-idle timeout + recovery without reset
        v_before = valid_cnt;
        e_before = error_cnt;
        drive_sync_bit(1'b0);
        drive_sync_bit(1'b1);
        drive_sync_bit(1'b0);
        drive_sync_bit(1'b1);
        // Stall longer than TB_TIMEOUT (40 cycles)
        repeat (TB_TIMEOUT + 5) @(posedge clk);
        check_cond((valid_cnt == v_before) && (error_cnt == e_before + 1),
                   "Test 6a: Mid-frame stall triggers timeout error pulse");

        drive_ps2_frame(8'h1C, 1'b0, 1'b0, 1'b0);
        check_cond((valid_cnt == v_before + 1) && (error_cnt == e_before + 1) && (last_valid_data == 8'h1C),
                   "Test 6b: Clean recovery (0x1C) after timeout without reset");

        // Test 7: Synchronous reset mid-frame aborts cleanly
        v_before = valid_cnt;
        e_before = error_cnt;
        drive_sync_bit(1'b0);
        drive_sync_bit(1'b1);
        @(negedge clk);
        rst = 1'b1;
        repeat (2) @(posedge clk);
        @(negedge clk);
        rst = 1'b0;
        repeat (2) @(posedge clk);
        drive_ps2_frame(8'h1C, 1'b0, 1'b0, 1'b0);
        check_cond((valid_cnt == v_before + 1) && (error_cnt == e_before) && (last_valid_data == 8'h1C),
                   "Test 7: Synchronous reset mid-frame clears state cleanly");

        $display("============================================================");
        $display("  Summary: Passed=%0d, Failed=%0d", pass_count, fail_count);
        if (fail_count == 0) begin
            $display("  ALL TESTS PASSED");
        end else begin
            $display("  TESTS FAILED");
        end
        $display("============================================================");
        $finish;
    end

endmodule

`resetall
