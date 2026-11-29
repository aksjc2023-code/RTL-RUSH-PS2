# Design Intent & Architectural Rationale — PS/2 Keyboard Receiver

## 1. Modular Partitioning (Datapath vs. Control Separation)
The receiver is cleanly partitioned into three single-responsibility sub-modules wired together by a purely structural top-level module:

1. **`ps2_sync_edge` (Input Conditioning & CDC):**
   - Isolates asynchronous external pins (`ps2_clk_i`, `ps2_data_i`) from the synchronous core.
   - Uses dedicated 2-FF synchronizer chains for clock and data plus a 3rd flip-flop on `ps2_clk` for edge detection (`~sync_1 & sync_2`, i.e., `ps2_clk_sync2_reg & ~ps2_clk_sync1_reg` as named in our design — previous value HIGH `1`, current synchronized value LOW `0`).
2. **`ps2_frame_rx` (Physical-Layer Frame Deserializer & Validator):**
   - Owns bit counting (`0..10`), 11-bit shift register (`shift_reg`), idle timeout watchdog (`timeout_cnt_reg`), and frame integrity checking (start bit, odd parity, stop bit).
   - Decouples serial bit framing completely from Scan Code Set 2 protocol semantics.
3. **`ps2_event_decoder` (Protocol-Layer Scan-Code FSM):**
   - Owns Scan Code Set 2 multi-byte state (`ST_NORMAL`, `ST_BREAK`, `ST_EXTENDED`, `ST_EXT_BREAK`), `F0`/`E0` prefix retention, bonus `E0` arrow-key decoding, and error-triggered prefix clearing.
4. **`ps2_keyboard_rx_top` (Structural Top-Level Integration):**
   - Zero behavioral logic; connects sub-modules exclusively with named `.port(wire)` associations and exposes the frozen IP interface.

## 2. Key Architectural Decisions

### 2.1 Synchronizer Reset Value (`1'b1`) in `ps2_sync_edge`
- PS/2 `ps2_clk_i` and `ps2_data_i` are open-drain pulled-up signals that **idle HIGH (`1'b1`)**.
- Resetting the synchronizer and edge-detector flip-flops to `1'b1` prevents a spurious false falling-edge pulse when `rst` deasserts while the PS/2 bus is idle.

### 2.2 Capturing Full 11-Bit Frames Before Rejecting Bad Start Bits
- In `ST_IDLE`, any `ps2_clk_fall_i` transitions `ps2_frame_rx` into `ST_RECV` (capturing bit 0, then bits `1..10`) regardless of whether `ps2_data_sync_i` is `0` or `1` at bit 0.
- Start bit (`shift_reg[0] == 1'b0`), odd parity (`^shift_reg[9:1] == 1'b1`), and stop bit (`shift_reg[10] == 1'b1`) are all checked together in `ST_CHECK`.
- **Why:** If an 11-bit frame arrives with a corrupted start bit (`1'b1`), rejecting immediately on bit 0 would cause the receiver to wait inside the remaining 10 clock pulses of that damaged frame, treating one of the data/parity bits as the next start bit (**bit-slip**). Capturing all 11 bits keeps frame alignment locked to the 11-clock boundary, while a lone spurious clock glitch is safely aborted by `IDLE_TIMEOUT_CYCLES`.

### 2.3 Three-State `ps2_frame_rx` FSM & Finalize-State Invariant
- `ps2_frame_rx` uses `ST_IDLE` -> `ST_RECV` -> `ST_CHECK` rather than validating combinationally on the 11th edge.
- **Why:** Checking `shift_reg[10:0]` inside `ST_CHECK` strictly adheres to `vf-rtl`'s **Finalize-State Invariant** (outputs and validation read purely registered `_reg` values, never `_next` wires), eliminates long combinational paths from `ps2_data_sync_i` through the 9-input XOR parity tree, and guarantees clean 1-cycle registered `frame_valid_o` / `frame_error_o` pulses.

### 2.4 Error-Triggered Prefix Clearing & Malformed Prefix Handling
- When `frame_error_i` is pulsed, `ps2_event_decoder` immediately returns to `ST_NORMAL`, clearing any pending `F0`, `E0`, or `E0 F0` state and asserting `error_o` for 1 cycle.
- Similarly, if unexpected prefix combinations appear in valid frames (e.g., `E0` followed by `E0` stays in `ST_EXTENDED`; `F0` followed by `F0` stays in `ST_BREAK`; `E0 F0` followed by `F0` or `E0` resets/holds cleanly without emitting a fake keycode), bare prefixes never emit `event_valid_o`.

### 2.5 Bonus Arrow-Key Flag Design (`is_extended_o`, `is_arrow_o`, `arrow_dir_o`)
- Emitting `is_extended_o` cleanly disambiguates `E0`-prefixed keys from ordinary keys with the same low scan code (e.g., keypad `8` = `75` vs. Up Arrow = `E0 75`).
- Adding `is_arrow_o` and `arrow_dir_o[1:0]` directly inside `ps2_event_decoder` provides instant hardware decoding for the four bonus arrow keys (`75`=UP, `72`=DOWN, `6B`=LEFT, `74`=RIGHT) when and only when `is_extended_o` is active.

## 3. Interface Lock Policy
All module names, parameter names, port names, directions, widths, reset polarity, and handshake semantics specified in `docs/architecture.md` are **locked** at the end of Part 0. Parts 1–5 must implement this exact contract without altering interfaces.
