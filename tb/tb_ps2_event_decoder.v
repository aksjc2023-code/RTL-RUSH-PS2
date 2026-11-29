`resetall
`timescale 1ns / 1ps
`default_nettype none

//------------------------------------------------------------------------------
// Testbench   : tb_ps2_event_decoder
// Description : Self-checking unit testbench for ps2_event_decoder (Part 3).
//               Verifies ordinary press/release (1C -> F0 -> 1C), bonus E0
//               arrow keys (press and release), non-extended disambiguation,
//               extended non-arrow keys, error prefix clearing across all
//               states, and repeated prefix handling.
//------------------------------------------------------------------------------
module tb_ps2_event_decoder;

    localparam CLK_HALF_NS = 10;

    //--------------------------------------------------------------------------
    // Testbench Signals
    //--------------------------------------------------------------------------
    reg        clk           = 1'b0;
    reg        rst           = 1'b1;
    reg        frame_valid_i = 1'b0;
    reg  [7:0] frame_data_i  = 8'h00;
    reg        frame_error_i = 1'b0;

    wire       event_valid_o;
    wire [7:0] scan_code_o;
    wire       is_release_o;
    wire       is_extended_o;
    wire       is_arrow_o;
    wire [1:0] arrow_dir_o;
    wire       error_o;

    integer    pass_count    = 0;
    integer    fail_count    = 0;
    integer    event_cnt     = 0;
    integer    error_cnt     = 0;

    reg  [7:0] last_code     = 8'h00;
    reg        last_rel      = 1'b0;
    reg        last_ext      = 1'b0;
    reg        last_arr      = 1'b0;
    reg  [1:0] last_dir      = 2'd0;

    reg        prev_ev_seen  = 1'b0;
    reg        prev_err_seen = 1'b0;

    //--------------------------------------------------------------------------
    // Device Under Test
    //--------------------------------------------------------------------------
    ps2_event_decoder u_dut (
        .clk           (clk),
        .rst           (rst),
        .frame_valid_i (frame_valid_i),
        .frame_data_i  (frame_data_i),
        .frame_error_i (frame_error_i),
        .event_valid_o (event_valid_o),
        .scan_code_o   (scan_code_o),
        .is_release_o  (is_release_o),
        .is_extended_o (is_extended_o),
        .is_arrow_o    (is_arrow_o),
        .arrow_dir_o   (arrow_dir_o),
        .error_o       (error_o)
    );

    //--------------------------------------------------------------------------
    // 50 MHz System Clock
    //--------------------------------------------------------------------------
    always #CLK_HALF_NS clk = ~clk;

    //--------------------------------------------------------------------------
    // Synchronous Output Monitor & 1-Cycle Pulse Checker
    //--------------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            prev_ev_seen  = 1'b0;
            prev_err_seen = 1'b0;
        end else begin
            if (event_valid_o && prev_ev_seen) begin
                $display("[FAIL] t=%0t event_valid_o stayed HIGH > 1 cycle", $time);
                fail_count = fail_count + 1;
            end
            if (error_o && prev_err_seen) begin
                $display("[FAIL] t=%0t error_o stayed HIGH > 1 cycle", $time);
                fail_count = fail_count + 1;
            end
            if (event_valid_o && error_o) begin
                $display("[FAIL] t=%0t event_valid_o and error_o asserted together", $time);
                fail_count = fail_count + 1;
            end
            if (event_valid_o) begin
                event_cnt = event_cnt + 1;
                last_code = scan_code_o;
                last_rel  = is_release_o;
                last_ext  = is_extended_o;
                last_arr  = is_arrow_o;
                last_dir  = arrow_dir_o;
                $display("[MON ] t=%0t EVENT #%0d code=0x%02h rel=%b ext=%b arr=%b dir=%0d",
                         $time, event_cnt, scan_code_o, is_release_o,
                         is_extended_o, is_arrow_o, arrow_dir_o);
            end
            if (error_o) begin
                error_cnt = error_cnt + 1;
                $display("[MON ] t=%0t ERROR #%0d", $time, error_cnt);
            end
            prev_ev_seen  = event_valid_o;
            prev_err_seen = error_o;
        end
    end

    //--------------------------------------------------------------------------
    // Helper Tasks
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

    task send_valid_byte;
        input [7:0] byte_val;
        begin
            @(negedge clk);
            frame_data_i  = byte_val;
            frame_valid_i = 1'b1;
            frame_error_i = 1'b0;
            @(posedge clk);
            @(negedge clk);
            frame_valid_i = 1'b0;
            repeat (2) @(posedge clk);
        end
    endtask

    task send_frame_error;
        begin
            @(negedge clk);
            frame_valid_i = 1'b0;
            frame_error_i = 1'b1;
            @(posedge clk);
            @(negedge clk);
            frame_error_i = 1'b0;
            repeat (2) @(posedge clk);
        end
    endtask

    //--------------------------------------------------------------------------
    // Main Test Sequence
    //--------------------------------------------------------------------------
    integer ev_before;
    integer err_before;

    initial begin
        $dumpfile("logs/tb_ps2_event_decoder.vcd");
        $dumpvars(0, tb_ps2_event_decoder);

        $display("============================================================");
        $display("  Part 3 Unit Testbench: ps2_event_decoder");
        $display("============================================================");

        // Test 1: Reset default outputs
        repeat (4) @(posedge clk);
        check_cond((event_valid_o == 1'b0) && (error_o == 1'b0) &&
                   (scan_code_o == 8'h00) && (is_release_o == 1'b0) &&
                   (is_extended_o == 1'b0) && (is_arrow_o == 1'b0) &&
                   (arrow_dir_o == 2'd0),
                   "Test 1: Reset outputs idle cleanly");
        @(negedge clk);
        rst = 1'b0;
        repeat (2) @(posedge clk);

        // Test 2: Ordinary press & release (1C -> F0 -> 1C)
        ev_before  = event_cnt;
        err_before = error_cnt;
        send_valid_byte(8'h1C);
        check_cond((event_cnt == ev_before + 1) && (last_code == 8'h1C) &&
                   (last_rel == 1'b0) && (last_ext == 1'b0) && (last_arr == 1'b0),
                   "Test 2a: 0x1C emits press event");

        send_valid_byte(8'hF0);
        check_cond((event_cnt == ev_before + 1),
                   "Test 2b: Bare 0xF0 emits no event");

        send_valid_byte(8'h1C);
        check_cond((event_cnt == ev_before + 2) && (err_before == error_cnt) &&
                   (last_code == 8'h1C) && (last_rel == 1'b1) &&
                   (last_ext == 1'b0) && (last_arr == 1'b0),
                   "Test 2c: 0xF0 -> 0x1C emits release event");

        // Test 3: Bonus E0 arrow presses (Up=75, Down=72, Left=6B, Right=74)
        ev_before = event_cnt;
        send_valid_byte(8'hE0);
        check_cond((event_cnt == ev_before),
                   "Test 3a: Bare 0xE0 emits no event");
        send_valid_byte(8'h75);
        check_cond((event_cnt == ev_before + 1) && (last_code == 8'h75) &&
                   (last_rel == 1'b0) && (last_ext == 1'b1) &&
                   (last_arr == 1'b1) && (last_dir == 2'd0),
                   "Test 3b: E0 75 decoded as Up Arrow press (dir=0)");

        send_valid_byte(8'hE0);
        send_valid_byte(8'h72);
        check_cond((event_cnt == ev_before + 2) && (last_code == 8'h72) &&
                   (last_rel == 1'b0) && (last_ext == 1'b1) &&
                   (last_arr == 1'b1) && (last_dir == 2'd1),
                   "Test 3c: E0 72 decoded as Down Arrow press (dir=1)");

        send_valid_byte(8'hE0);
        send_valid_byte(8'h6B);
        check_cond((event_cnt == ev_before + 3) && (last_code == 8'h6B) &&
                   (last_rel == 1'b0) && (last_ext == 1'b1) &&
                   (last_arr == 1'b1) && (last_dir == 2'd2),
                   "Test 3d: E0 6B decoded as Left Arrow press (dir=2)");

        send_valid_byte(8'hE0);
        send_valid_byte(8'h74);
        check_cond((event_cnt == ev_before + 4) && (last_code == 8'h74) &&
                   (last_rel == 1'b0) && (last_ext == 1'b1) &&
                   (last_arr == 1'b1) && (last_dir == 2'd3),
                   "Test 3e: E0 74 decoded as Right Arrow press (dir=3)");

        // Test 4: Bonus E0 F0 arrow releases
        ev_before = event_cnt;
        send_valid_byte(8'hE0);
        send_valid_byte(8'hF0);
        check_cond((event_cnt == ev_before),
                   "Test 4a: E0 F0 emits no event before key byte");
        send_valid_byte(8'h75);
        check_cond((event_cnt == ev_before + 1) && (last_code == 8'h75) &&
                   (last_rel == 1'b1) && (last_ext == 1'b1) &&
                   (last_arr == 1'b1) && (last_dir == 2'd0),
                   "Test 4b: E0 F0 75 decoded as Up Arrow release");

        send_valid_byte(8'hE0);
        send_valid_byte(8'hF0);
        send_valid_byte(8'h72);
        check_cond((event_cnt == ev_before + 2) && (last_code == 8'h72) &&
                   (last_rel == 1'b1) && (last_ext == 1'b1) &&
                   (last_arr == 1'b1) && (last_dir == 2'd1),
                   "Test 4c: E0 F0 72 decoded as Down Arrow release");

        send_valid_byte(8'hE0);
        send_valid_byte(8'hF0);
        send_valid_byte(8'h6B);
        check_cond((event_cnt == ev_before + 3) && (last_code == 8'h6B) &&
                   (last_rel == 1'b1) && (last_ext == 1'b1) &&
                   (last_arr == 1'b1) && (last_dir == 2'd2),
                   "Test 4d: E0 F0 6B decoded as Left Arrow release");

        send_valid_byte(8'hE0);
        send_valid_byte(8'hF0);
        send_valid_byte(8'h74);
        check_cond((event_cnt == ev_before + 4) && (last_code == 8'h74) &&
                   (last_rel == 1'b1) && (last_ext == 1'b1) &&
                   (last_arr == 1'b1) && (last_dir == 2'd3),
                   "Test 4e: E0 F0 74 decoded as Right Arrow release");

        // Test 5: Disambiguation (ordinary 75/72/6B/74 vs extended non-arrow E0 14)
        ev_before = event_cnt;
        send_valid_byte(8'h75);
        check_cond((event_cnt == ev_before + 1) && (last_code == 8'h75) &&
                   (last_rel == 1'b0) && (last_ext == 1'b0) && (last_arr == 1'b0),
                   "Test 5a: Non-extended 0x75 is NOT flagged as arrow");

        send_valid_byte(8'hF0);
        send_valid_byte(8'h6B);
        check_cond((event_cnt == ev_before + 2) && (last_code == 8'h6B) &&
                   (last_rel == 1'b1) && (last_ext == 1'b0) && (last_arr == 1'b0),
                   "Test 5b: Non-extended F0 6B is release without arrow flag");

        send_valid_byte(8'hE0);
        send_valid_byte(8'h14);
        check_cond((event_cnt == ev_before + 3) && (last_code == 8'h14) &&
                   (last_rel == 1'b0) && (last_ext == 1'b1) && (last_arr == 1'b0),
                   "Test 5c: Extended non-arrow E0 14 sets is_extended=1, is_arrow=0");

        // Test 6: Error clears pending prefixes across ST_NORMAL, ST_BREAK, ST_EXTENDED, ST_EXT_BREAK
        // 6a: Error in ST_NORMAL
        ev_before  = event_cnt;
        err_before = error_cnt;
        send_frame_error();
        check_cond((event_cnt == ev_before) && (error_cnt == err_before + 1),
                   "Test 6a: Error in ST_NORMAL pulses error_o with 0 events");

        // 6b: Error interrupting F0 (ST_BREAK)
        send_valid_byte(8'hF0);
        send_frame_error();
        send_valid_byte(8'h1C);
        check_cond((event_cnt == ev_before + 1) && (error_cnt == err_before + 2) &&
                   (last_code == 8'h1C) && (last_rel == 1'b0) && (last_ext == 1'b0),
                   "Test 6b: Error clears pending F0 so next 0x1C is normal press");

        // 6c: Error interrupting E0 (ST_EXTENDED)
        send_valid_byte(8'hE0);
        send_frame_error();
        send_valid_byte(8'h75);
        check_cond((event_cnt == ev_before + 2) && (error_cnt == err_before + 3) &&
                   (last_code == 8'h75) && (last_rel == 1'b0) &&
                   (last_ext == 1'b0) && (last_arr == 1'b0),
                   "Test 6c: Error clears pending E0 so next 0x75 is ordinary key");

        // 6d: Error interrupting E0 F0 (ST_EXT_BREAK)
        send_valid_byte(8'hE0);
        send_valid_byte(8'hF0);
        send_frame_error();
        send_valid_byte(8'h74);
        check_cond((event_cnt == ev_before + 3) && (error_cnt == err_before + 4) &&
                   (last_code == 8'h74) && (last_rel == 1'b0) &&
                   (last_ext == 1'b0) && (last_arr == 1'b0),
                   "Test 6d: Error clears pending E0 F0 so next 0x74 is ordinary press");

        // Test 7: Repeated prefixes (F0 F0 1C and E0 E0 75)
        ev_before = event_cnt;
        send_valid_byte(8'hF0);
        send_valid_byte(8'hF0);
        send_valid_byte(8'h1C);
        check_cond((event_cnt == ev_before + 1) && (last_code == 8'h1C) &&
                   (last_rel == 1'b1) && (last_ext == 1'b0),
                   "Test 7a: Repeated F0 F0 1C produces 1 ordinary release");

        send_valid_byte(8'hE0);
        send_valid_byte(8'hE0);
        send_valid_byte(8'h75);
        check_cond((event_cnt == ev_before + 2) && (last_code == 8'h75) &&
                   (last_rel == 1'b0) && (last_ext == 1'b1) &&
                   (last_arr == 1'b1) && (last_dir == 2'd0),
                   "Test 7b: Repeated E0 E0 75 produces 1 Up-arrow press");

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
