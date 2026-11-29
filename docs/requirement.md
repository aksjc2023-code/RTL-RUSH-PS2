# Functional Requirements — Problem 02: PS/2 Keyboard Receiver

**Source Specification:** RTL RUSH 2026 (B.Tech 2nd Year Problem Statements), Problem 02: *PS/2 keyboard receiver* (pp. 5–6).

## 1. Core Objective
Build a synthesizable **PS/2 Scan Code Set 2** keyboard receiver that decodes serial keyboard frames and reports key **press** and **release** events for:
- Ordinary one-byte Scan Code Set 2 keys (make codes).
- `F0`-prefixed key release sequences (break codes).
- **Bonus:** `E0`-prefixed extended keys, specifically arrow-key press and release events (`E0 75`, `E0 72`, `E0 6B`, `E0 74` and their `E0 F0 ...` release sequences).

## 2. Functional Subsystems

### 2.1 Input Sampling (CDC & Edge Detection)
- Synchronize the asynchronous external PS/2 clock (`ps2_clk_i`) and data (`ps2_data_i`) lines into the system clock (`clk`) domain using **2-flip-flop (2-FF) synchronizers** to prevent metastability.
- Detect the **falling edge** of the synchronized `ps2_clk_i` (when PS/2 data is stable and valid according to the PS/2 protocol).
- Sample one bit of synchronized `ps2_data_i` per detected falling edge.

### 2.2 11-Bit Frame Validation
- Each PS/2 serial frame consists of **11 bits** transmitted **least-significant bit (LSB) first**:
  1. `bit 0`: Start bit — must be `1'b0`.
  2. `bits 1..8`: 8 data bits `d0..d7` (LSB `d0` arrives first, MSB `d7` arrives last).
  3. `bit 9`: Odd-parity bit — total number of `1`s across `{data[7:0], parity}` must be odd (`^{data[7:0], parity} == 1'b1`).
  4. `bit 10`: Stop bit — must be `1'b1`.
- **Damaged Frame Handling & Recovery:**
  - If any frame validation check fails (**bad start bit**, **bad odd parity**, **bad stop bit**, or **mid-frame bus-idle timeout**):
    - Discard the damaged frame completely.
    - **Clear any pending prefix state (`F0` and/or `E0`)** in the decoder so a corrupted sequence never leaks into the next keystroke.
    - Pulse `error_o` HIGH for **1 system clock cycle**.
    - Generate **no** `event_valid_o` pulse.
    - Return cleanly to idle so the very next valid frame is decoded **without requiring a reset**.
- **Bus-Idle Timeout / Resynchronization Safeguard:**
  - If a frame transfer starts and stalls mid-frame (no `ps2_clk_i` falling edge arrives for `IDLE_TIMEOUT_CYCLES` system clock cycles), abort the incomplete frame, clear pending prefix state, pulse `error_o` for 1 cycle, and return to idle so a stray clock glitch cannot permanently hang the receiver.

### 2.3 Event Decoder (Essential + Bonus)
- **Essential (`F0` Break Prefix & Ordinary Keys):**
  - Decode ordinary one-byte Scan Code Set 2 make codes (`scan_code_o = byte`, `is_release_o = 1'b0`, `is_extended_o = 1'b0`).
  - Remember a valid `F0` prefix byte until the next valid key byte, then emit a release event (`scan_code_o = byte`, `is_release_o = 1'b1`, `is_extended_o = 1'b0`) and clear the pending `F0` state.
  - Emit a **1-cycle** `event_valid_o` pulse per completed key event.
  - A prefix byte alone (`F0`, `E0`, or `E0` followed by `F0`) **MUST NOT** generate an `event_valid_o` pulse.
- **Bonus (`E0`-Prefixed Arrow Keys & Extended Keys):**
  - Remember a valid `E0` prefix byte until the sequence completes (`E0 <code >` for extended press; `E0 F0 <code>` for extended release).
  - Decode `E0`-prefixed arrow keys cleanly alongside general `E0`-prefixed keys:
    - **Up Arrow:** `E0 75` (press) / `E0 F0 75` (release) -> `arrow_dir_o = 2'd0`, `is_arrow_o = 1'b1`
    - **Down Arrow:** `E0 72` (press) / `E0 F0 72` (release) -> `arrow_dir_o = 2'd1`, `is_arrow_o = 1'b1`
    - **Left Arrow:** `E0 6B` (press) / `E0 F0 6B` (release) -> `arrow_dir_o = 2'd2`, `is_arrow_o = 1'b1`
    - **Right Arrow:** `E0 74` (press) / `E0 F0 74` (release) -> `arrow_dir_o = 2'd3`, `is_arrow_o = 1'b1`
  - Output `is_extended_o`, `is_arrow_o`, and `arrow_dir_o[1:0]` alongside `scan_code_o[7:0]`, `is_release_o`, and `event_valid_o`.
  - **Disambiguation Rule:** Ordinary (non-extended) keys sharing the same low scan-code byte (`8'h75`, `8'h72`, `8'h6B`, `8'h74` without a preceding `E0` — e.g., numeric keypad keys) **MUST** report `is_extended_o = 1'b0` and `is_arrow_o = 1'b0`.
  - If a damaged frame occurs while `E0`, `F0`, or `E0 F0` is pending, **all** pending prefix state is cleared and `error_o` pulses for 1 cycle with no event.

## 3. Required Acceptance & Bonus Verification Tests
All verification is self-checking in Verilog testbenches with human-readable console traces and VCD dumps (`$dumpfile` / `$dumpvars`) for GTKWave:

1. **Demonstration Test ("Press A, then release it"):**
   - Drive serial PS/2 frames for bytes `8'h1C`, `8'hF0`, `8'h1C`.
   - Verify **exactly 2 events** are emitted, both with `scan_code_o = 8'h1C` and `is_extended_o = 1'b0`:
     - Event 1: `is_release_o = 1'b0` (press)
     - Event 2: `is_release_o = 1'b1` (release)
2. **Error Recovery Test:**
   - Inject a bad-parity 11-bit frame immediately followed by a valid key press frame.
   - Verify **1** `error_o` pulse, **0** `event_valid_o` pulses for the damaged frame, and clean decoding of the following valid press **without asserting `rst`**.
   - Additionally verify:
     - Bad start bit (`1'b1`) and bad stop bit (`1'b0`).
     - Stalled mid-frame timeout recovery.
     - Damaged frames interrupting pending `F0`, `E0`, and `E0 F0` prefixes (verifying prefix state is cleared so the subsequent valid frame is treated as a fresh normal press).
3. **Bonus Mixed-Sequence Test (`E0` Arrow Keys + Ordinary Keys):**
   - Drive a sequence mixing `E0`-prefixed arrow presses and releases (Up `75`, Down `72`, Left `6B`, Right `74`) with ordinary key presses/releases (including non-extended `8'h75` / `8'h1C`).
   - Verify exact event count, `scan_code_o`, `is_release_o`, `is_extended_o`, `is_arrow_o`, `arrow_dir_o`, and zero spurious `event_valid_o` pulses on bare `E0` or `F0` prefixes.
