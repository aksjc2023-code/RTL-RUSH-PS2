`resetall
`timescale 1ns / 1ps
`default_nettype none

//------------------------------------------------------------------------------
// Testbench   : tb_ps2_keyboard_rx_top
// Description : Self-checking full-system acceptance & bonus testbench for
//               ps2_keyboard_rx_top (Part 5).
//               Covers:
//                 1. Reset & idle-HIGH stability
//                 2. Mandatory demo: 1C -> F0 -> 1C (2 events: press + release)
//                 3. Mandatory error recovery: bad parity -> valid 1C (no reset)
//                 4. Bad start, bad stop, mid-frame timeout & prefix clearing
//                    after damaged F0, E0, and E0 F0 sequences
//                 5. Bonus mixed sequence: E0 arrows (press/release) + ordinary
//                    keys (including non-extended 0x75 disambiguation)
//                 6. Deterministic 50-op randomized stress & fault-recovery suite
//------------------------------------------------------------------------------
module tb_ps2_keyboard_rx_top;

    localparam CLK_HALF_NS       = 10;     // 50 MHz system clock (20 ns period)
    localparam TB_TIMEOUT_WIDTH  = 16;
    localparam [15:0] TB_TIMEOUT = 16'd80; // Fast timeout override for simulation

    //--------------------------------------------------------------------------
    // Testbench Signals
    //--------------------------------------------------------------------------
    reg        clk        = 1'b0;
    reg        rst        = 1'b1;
    reg        ps2_clk_i  = 1'b1;
    reg        ps2_data_i = 1'b1;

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
    // Device Under Test (Full Structural Receiver Pipeline)
    //--------------------------------------------------------------------------
    ps2_keyboard_rx_top #(
        .TIMEOUT_WIDTH       (TB_TIMEOUT_WIDTH),
        .IDLE_TIMEOUT_CYCLES (TB_TIMEOUT)
    ) u_dut (
        .clk           (clk),
        .rst           (rst),
        .ps2_clk_i     (ps2_clk_i),
        .ps2_data_i    (ps2_data_i),
        .event_valid_o (event_valid_o),
        .scan_code_o   (scan_code_o),
        .is_release_o  (is_release_o),
        .is_extended_o (is_extended_o),
        .is_arrow_o    (is_arrow_o),
        .arrow_dir_o   (arrow_dir_o),
        .error_o       (error_o)
    );

    //--------------------------------------------------------------------------
    // 50 MHz System Clock Generator
    //--------------------------------------------------------------------------
    always #CLK_HALF_NS clk = ~clk;

    //--------------------------------------------------------------------------
    // Synchronous Output Monitor & 1-Cycle Pulse-Width Checker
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

    // Drive one asynchronous PS/2 bit (data setup -> clk fall -> hold -> clk rise)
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

    // Bit-bang a complete 11-bit PS/2 frame (LSB first) with optional fault injection
    task send_ps2_frame;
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

            // Bit 0: Start bit (0)
            send_ps2_bit(bad_start ? 1'b1 : 1'b0);

            // Bits 1..8: 8 Data bits, LSB first
            for (i = 0; i < 8; i = i + 1) begin
                send_ps2_bit(data_byte[i]);
            end

            // Bit 9: Odd parity bit
            send_ps2_bit(odd_par);

            // Bit 10: Stop bit (1)
            send_ps2_bit(bad_stop ? 1'b0 : 1'b1);

            // Return data line to idle HIGH and wait for CDC + ST_CHECK + Decoder
            ps2_data_i = 1'b1;
            repeat (10) @(posedge clk);
        end
    endtask

    //--------------------------------------------------------------------------
    // Main Acceptance & Bonus Verification Sequence
    //--------------------------------------------------------------------------
    integer    ev_before;
    integer    err_before;
    integer    rng_seed          = 32'h20260002;
    integer    rand_iter;
    integer    rand_raw;
    integer    op_kind;
    integer    fault_kind;
    integer    exp_ev_delta;
    integer    exp_err_delta;
    integer    stress_mismatches;
    reg  [7:0] rand_byte;
    reg  [1:0] arrow_idx;
    reg  [7:0] arrow_code;

    initial begin
        $dumpfile("logs/tb_ps2_keyboard_rx_top.vcd");
        $dumpvars(0, tb_ps2_keyboard_rx_top);

        $display("============================================================");
        $display("  Part 5 Full System Testbench: ps2_keyboard_rx_top");
        $display("============================================================");

        // ---------------------------------------------------------------------
        // Test 1: Reset & Idle-HIGH Stability
        // ---------------------------------------------------------------------
        repeat (5) @(posedge clk);
        @(negedge clk);
        rst = 1'b0;
        repeat (10) @(posedge clk);
        check_cond((event_cnt == 0) && (error_cnt == 0) &&
                   (event_valid_o == 1'b0) && (error_o == 1'b0),
                   "Test 1: Reset and idle-HIGH stability (0 spurious events/errors)");

        // ---------------------------------------------------------------------
        // Test 2: Mandatory Acceptance Demo ("Press A, then release A": 1C -> F0 -> 1C)
        // ---------------------------------------------------------------------
        ev_before  = event_cnt;
        err_before = error_cnt;
        send_ps2_frame(8'h1C, 1'b0, 1'b0, 1'b0);
        check_cond((event_cnt == ev_before + 1) && (last_code == 8'h1C) &&
                   (last_rel == 1'b0) && (last_ext == 1'b0) && (last_arr == 1'b0),
                   "Test 2a: 0x1C decoded as Press A (rel=0, ext=0)");

        send_ps2_frame(8'hF0, 1'b0, 1'b0, 1'b0);
        check_cond((event_cnt == ev_before + 1),
                   "Test 2b: Bare 0xF0 prefix produces 0 events");

        send_ps2_frame(8'h1C, 1'b0, 1'b0, 1'b0);
        check_cond((event_cnt == ev_before + 2) && (error_cnt == err_before) &&
                   (last_code == 8'h1C) && (last_rel == 1'b1) &&
                   (last_ext == 1'b0) && (last_arr == 1'b0),
                   "Test 2c: 0xF0 -> 0x1C decoded as Release A (exact 2 events total)");

        // ---------------------------------------------------------------------
        // Test 3: Mandatory Error Recovery (Bad Parity -> Valid 1C without Reset)
        // ---------------------------------------------------------------------
        ev_before  = event_cnt;
        err_before = error_cnt;
        send_ps2_frame(8'h1C, 1'b0, 1'b1, 1'b0);
        check_cond((event_cnt == ev_before) && (error_cnt == err_before + 1),
                   "Test 3a: Bad parity emits 1 error pulse and 0 events");

        send_ps2_frame(8'h1C, 1'b0, 1'b0, 1'b0);
        check_cond((event_cnt == ev_before + 1) && (error_cnt == err_before + 1) &&
                   (last_code == 8'h1C) && (last_rel == 1'b0) && (last_ext == 1'b0),
                   "Test 3b: Valid 0x1C press decoded immediately without reset");

        // ---------------------------------------------------------------------
        // Test 4: Additional Faults, Timeout & Pending Prefix Clearing
        // ---------------------------------------------------------------------
        // 4a: Bad start bit + recovery
        ev_before  = event_cnt;
        err_before = error_cnt;
        send_ps2_frame(8'h23, 1'b1, 1'b0, 1'b0);
        check_cond((event_cnt == ev_before) && (error_cnt == err_before + 1),
                   "Test 4a: Bad start bit emits 1 error pulse and 0 events");
        send_ps2_frame(8'h23, 1'b0, 1'b0, 1'b0);
        check_cond((event_cnt == ev_before + 1) && (last_code == 8'h23) && (last_rel == 1'b0),
                   "Test 4b: Clean recovery after bad start bit");

        // 4c: Bad stop bit + recovery
        ev_before  = event_cnt;
        err_before = error_cnt;
        send_ps2_frame(8'h34, 1'b0, 1'b0, 1'b1);
        check_cond((event_cnt == ev_before) && (error_cnt == err_before + 1),
                   "Test 4c: Bad stop bit emits 1 error pulse and 0 events");
        send_ps2_frame(8'h34, 1'b0, 1'b0, 1'b0);
        check_cond((event_cnt == ev_before + 1) && (last_code == 8'h34) && (last_rel == 1'b0),
                   "Test 4d: Clean recovery after bad stop bit");

        // 4e: Mid-frame stall timeout + recovery
        ev_before  = event_cnt;
        err_before = error_cnt;
        send_ps2_bit(1'b0);
        send_ps2_bit(1'b1);
        send_ps2_bit(1'b0);
        send_ps2_bit(1'b1);
        ps2_data_i = 1'b1;
        repeat (TB_TIMEOUT + 15) @(posedge clk);
        check_cond((event_cnt == ev_before) && (error_cnt == err_before + 1),
                   "Test 4e: Mid-frame stall triggers timeout error pulse");
        send_ps2_frame(8'h1C, 1'b0, 1'b0, 1'b0);
        check_cond((event_cnt == ev_before + 1) && (last_code == 8'h1C) && (last_rel == 1'b0),
                   "Test 4f: Clean recovery after mid-frame timeout");

        // 4g: Damaged frame clears pending F0 prefix
        ev_before  = event_cnt;
        err_before = error_cnt;
        send_ps2_frame(8'hF0, 1'b0, 1'b0, 1'b0);
        send_ps2_frame(8'h1C, 1'b0, 1'b1, 1'b0); // Bad parity interrupts F0
        send_ps2_frame(8'h1C, 1'b0, 1'b0, 1'b0); // Must be normal press, NOT release
        check_cond((event_cnt == ev_before + 1) && (error_cnt == err_before + 1) &&
                   (last_code == 8'h1C) && (last_rel == 1'b0) && (last_ext == 1'b0),
                   "Test 4g: Damaged frame clears pending F0 prefix");

        // 4h: Damaged frame clears pending E0 prefix
        ev_before  = event_cnt;
        err_before = error_cnt;
        send_ps2_frame(8'hE0, 1'b0, 1'b0, 1'b0);
        send_ps2_frame(8'h75, 1'b0, 1'b1, 1'b0); // Bad parity interrupts E0
        send_ps2_frame(8'h75, 1'b0, 1'b0, 1'b0); // Must be non-extended 0x75
        check_cond((event_cnt == ev_before + 1) && (error_cnt == err_before + 1) &&
                   (last_code == 8'h75) && (last_rel == 1'b0) &&
                   (last_ext == 1'b0) && (last_arr == 1'b0),
                   "Test 4h: Damaged frame clears pending E0 prefix");

        // 4i: Damaged frame clears pending E0 F0 prefix
        ev_before  = event_cnt;
        err_before = error_cnt;
        send_ps2_frame(8'hE0, 1'b0, 1'b0, 1'b0);
        send_ps2_frame(8'hF0, 1'b0, 1'b0, 1'b0);
        send_ps2_frame(8'h74, 1'b0, 1'b0, 1'b1); // Bad stop interrupts E0 F0
        send_ps2_frame(8'h74, 1'b0, 1'b0, 1'b0); // Must be ordinary press
        check_cond((event_cnt == ev_before + 1) && (error_cnt == err_before + 1) &&
                   (last_code == 8'h74) && (last_rel == 1'b0) &&
                   (last_ext == 1'b0) && (last_arr == 1'b0),
                   "Test 4i: Damaged frame clears pending E0 F0 prefix");

        // ---------------------------------------------------------------------
        // Test 5: Bonus Mixed Sequence (E0 Arrows + Ordinary Keys)
        // ---------------------------------------------------------------------
        ev_before  = event_cnt;
        err_before = error_cnt;

        // 1. Up Arrow press (E0 75)
        send_ps2_frame(8'hE0, 1'b0, 1'b0, 1'b0);
        send_ps2_frame(8'h75, 1'b0, 1'b0, 1'b0);
        check_cond((last_code == 8'h75) && (last_rel == 1'b0) && (last_ext == 1'b1) &&
                   (last_arr == 1'b1) && (last_dir == 2'd0),
                   "Test 5a: E0 75 -> Up Arrow press (dir=0)");

        // 2. Ordinary key 'A' press (1C)
        send_ps2_frame(8'h1C, 1'b0, 1'b0, 1'b0);
        check_cond((last_code == 8'h1C) && (last_rel == 1'b0) && (last_ext == 1'b0) &&
                   (last_arr == 1'b0),
                   "Test 5b: Mixed ordinary 1C -> Press A (ext=0, arr=0)");

        // 3. Up Arrow release (E0 F0 75)
        send_ps2_frame(8'hE0, 1'b0, 1'b0, 1'b0);
        send_ps2_frame(8'hF0, 1'b0, 1'b0, 1'b0);
        send_ps2_frame(8'h75, 1'b0, 1'b0, 1'b0);
        check_cond((last_code == 8'h75) && (last_rel == 1'b1) && (last_ext == 1'b1) &&
                   (last_arr == 1'b1) && (last_dir == 2'd0),
                   "Test 5c: E0 F0 75 -> Up Arrow release");

        // 4. Down Arrow press (E0 72) & release (E0 F0 72)
        send_ps2_frame(8'hE0, 1'b0, 1'b0, 1'b0);
        send_ps2_frame(8'h72, 1'b0, 1'b0, 1'b0);
        check_cond((last_code == 8'h72) && (last_rel == 1'b0) && (last_ext == 1'b1) &&
                   (last_arr == 1'b1) && (last_dir == 2'd1),
                   "Test 5d: E0 72 -> Down Arrow press (dir=1)");

        send_ps2_frame(8'hE0, 1'b0, 1'b0, 1'b0);
        send_ps2_frame(8'hF0, 1'b0, 1'b0, 1'b0);
        send_ps2_frame(8'h72, 1'b0, 1'b0, 1'b0);
        check_cond((last_code == 8'h72) && (last_rel == 1'b1) && (last_ext == 1'b1) &&
                   (last_arr == 1'b1) && (last_dir == 2'd1),
                   "Test 5e: E0 F0 72 -> Down Arrow release");

        // 5. Ordinary numpad '8' (0x75 without E0) -> disambiguation check
        send_ps2_frame(8'h75, 1'b0, 1'b0, 1'b0);
        check_cond((last_code == 8'h75) && (last_rel == 1'b0) && (last_ext == 1'b0) &&
                   (last_arr == 1'b0),
                   "Test 5f: Non-extended 0x75 -> Ordinary key (ext=0, arr=0)");

        // 6. Left Arrow press (E0 6B) & release (E0 F0 6B)
        send_ps2_frame(8'hE0, 1'b0, 1'b0, 1'b0);
        send_ps2_frame(8'h6B, 1'b0, 1'b0, 1'b0);
        check_cond((last_code == 8'h6B) && (last_rel == 1'b0) && (last_ext == 1'b1) &&
                   (last_arr == 1'b1) && (last_dir == 2'd2),
                   "Test 5g: E0 6B -> Left Arrow press (dir=2)");

        send_ps2_frame(8'hE0, 1'b0, 1'b0, 1'b0);
        send_ps2_frame(8'hF0, 1'b0, 1'b0, 1'b0);
        send_ps2_frame(8'h6B, 1'b0, 1'b0, 1'b0);
        check_cond((last_code == 8'h6B) && (last_rel == 1'b1) && (last_ext == 1'b1) &&
                   (last_arr == 1'b1) && (last_dir == 2'd2),
                   "Test 5h: E0 F0 6B -> Left Arrow release");

        // 7. Right Arrow press (E0 74) & release (E0 F0 74)
        send_ps2_frame(8'hE0, 1'b0, 1'b0, 1'b0);
        send_ps2_frame(8'h74, 1'b0, 1'b0, 1'b0);
        check_cond((last_code == 8'h74) && (last_rel == 1'b0) && (last_ext == 1'b1) &&
                   (last_arr == 1'b1) && (last_dir == 2'd3),
                   "Test 5i: E0 74 -> Right Arrow press (dir=3)");

        send_ps2_frame(8'hE0, 1'b0, 1'b0, 1'b0);
        send_ps2_frame(8'hF0, 1'b0, 1'b0, 1'b0);
        send_ps2_frame(8'h74, 1'b0, 1'b0, 1'b0);
        check_cond((last_code == 8'h74) && (last_rel == 1'b1) && (last_ext == 1'b1) &&
                   (last_arr == 1'b1) && (last_dir == 2'd3),
                   "Test 5j: E0 F0 74 -> Right Arrow release");

        // 8. Ordinary key 'A' release (F0 1C)
        send_ps2_frame(8'hF0, 1'b0, 1'b0, 1'b0);
        send_ps2_frame(8'h1C, 1'b0, 1'b0, 1'b0);
        check_cond((last_code == 8'h1C) && (last_rel == 1'b1) && (last_ext == 1'b0) &&
                   (last_arr == 1'b0),
                   "Test 5k: F0 1C -> Release A (ext=0, arr=0)");

        check_cond((event_cnt == ev_before + 11) && (error_cnt == err_before),
                   "Test 5l: Mixed bonus sequence produced exact 11 events and 0 errors");

        // ---------------------------------------------------------------------
        // Test 6: 50-Op Deterministic Randomized Stress & Fault-Recovery Suite
        // ---------------------------------------------------------------------
        ev_before         = event_cnt;
        err_before        = error_cnt;
        exp_ev_delta      = 0;
        exp_err_delta     = 0;
        stress_mismatches = 0;

        for (rand_iter = 0; rand_iter < 50; rand_iter = rand_iter + 1) begin
            rand_raw  = $random(rng_seed) & 32'h7FFFFFFF;
            op_kind   = rand_raw % 6;
            rand_byte = 8'h15 + (rand_raw[5:0]);
            arrow_idx = rand_raw[7:6];
            case (arrow_idx)
                2'd0: arrow_code = 8'h75;
                2'd1: arrow_code = 8'h72;
                2'd2: arrow_code = 8'h6B;
                default: arrow_code = 8'h74;
            endcase

            case (op_kind)
                0: begin
                    // Ordinary key press
                    send_ps2_frame(rand_byte, 1'b0, 1'b0, 1'b0);
                    exp_ev_delta = exp_ev_delta + 1;
                    if ((last_code != rand_byte) || (last_rel != 1'b0) ||
                        (last_ext != 1'b0) || (last_arr != 1'b0)) begin
                        stress_mismatches = stress_mismatches + 1;
                    end
                end
                1: begin
                    // Ordinary key release (F0 + byte)
                    send_ps2_frame(8'hF0, 1'b0, 1'b0, 1'b0);
                    send_ps2_frame(rand_byte, 1'b0, 1'b0, 1'b0);
                    exp_ev_delta = exp_ev_delta + 1;
                    if ((last_code != rand_byte) || (last_rel != 1'b1) ||
                        (last_ext != 1'b0) || (last_arr != 1'b0)) begin
                        stress_mismatches = stress_mismatches + 1;
                    end
                end
                2: begin
                    // Extended arrow press (E0 + arrow)
                    send_ps2_frame(8'hE0, 1'b0, 1'b0, 1'b0);
                    send_ps2_frame(arrow_code, 1'b0, 1'b0, 1'b0);
                    exp_ev_delta = exp_ev_delta + 1;
                    if ((last_code != arrow_code) || (last_rel != 1'b0) ||
                        (last_ext != 1'b1) || (last_arr != 1'b1) ||
                        (last_dir != arrow_idx)) begin
                        stress_mismatches = stress_mismatches + 1;
                    end
                end
                3: begin
                    // Extended arrow release (E0 F0 + arrow)
                    send_ps2_frame(8'hE0, 1'b0, 1'b0, 1'b0);
                    send_ps2_frame(8'hF0, 1'b0, 1'b0, 1'b0);
                    send_ps2_frame(arrow_code, 1'b0, 1'b0, 1'b0);
                    exp_ev_delta = exp_ev_delta + 1;
                    if ((last_code != arrow_code) || (last_rel != 1'b1) ||
                        (last_ext != 1'b1) || (last_arr != 1'b1) ||
                        (last_dir != arrow_idx)) begin
                        stress_mismatches = stress_mismatches + 1;
                    end
                end
                4: begin
                    // Standalone bad frame (start / parity / stop)
                    fault_kind = (rand_raw >> 8) % 3;
                    send_ps2_frame(rand_byte,
                                   (fault_kind == 0) ? 1'b1 : 1'b0,
                                   (fault_kind == 1) ? 1'b1 : 1'b0,
                                   (fault_kind == 2) ? 1'b1 : 1'b0);
                    exp_err_delta = exp_err_delta + 1;
                end
                default: begin
                    // Prefix interrupted by bad parity, followed by valid 0x1C press
                    send_ps2_frame((rand_raw[8] ? 8'hE0 : 8'hF0), 1'b0, 1'b0, 1'b0);
                    send_ps2_frame(rand_byte, 1'b0, 1'b1, 1'b0);
                    send_ps2_frame(8'h1C, 1'b0, 1'b0, 1'b0);
                    exp_err_delta = exp_err_delta + 1;
                    exp_ev_delta  = exp_ev_delta + 1;
                    if ((last_code != 8'h1C) || (last_rel != 1'b0) ||
                        (last_ext != 1'b0) || (last_arr != 1'b0)) begin
                        stress_mismatches = stress_mismatches + 1;
                    end
                end
            endcase
        end

        check_cond((stress_mismatches == 0) &&
                   (event_cnt == ev_before + exp_ev_delta) &&
                   (error_cnt == err_before + exp_err_delta),
                   "Test 6: 50-op randomized stress & fault-recovery suite passed");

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
