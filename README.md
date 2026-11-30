<p align="center">
  <img src="docs/cover_banner.jpg" alt="PS/2 Keyboard Receiver FPGA/Verilog RTL Architecture Pipeline Banner" width="100%">
</p>

# PS/2 Keyboard Receiver (RTL RUSH 2026 — Problem 02)

A clean, modular, synthesizable **IEEE 1364-2001 (Verilog-2005)** PS/2 Scan Code Set 2 keyboard receiver IP core for FPGA and ASIC targets. It decodes ordinary keystrokes, `F0` release sequences, and **`E0`-prefixed arrow keys** with automatic zero-reset error recovery and **73/73** passing test assertions (`0` compiler warnings).

![HDL](https://img.shields.io/badge/HDL-Verilog--2001%20%2F%202005-blue)
![Tests](https://img.shields.io/badge/Tests-73%2F73%20passing-brightgreen)
![Warnings](https://img.shields.io/badge/iverilog%20--Wall-0%20warnings-brightgreen)
[![Release](https://img.shields.io/badge/Release-v1.0--eval-orange)](https://github.com/aksjc2023-code/RTL-RUSH-PS2/releases/tag/v1.0-eval)

---

## Key Engineering Highlights

- **Metastability-Safe 2-FF CDC (`ps2_sync_edge`):** Dual-flip-flop synchronizers on both `ps2_clk_i` and `ps2_data_i` reset to `1'b1` (matching open-drain idle-HIGH PS/2 lines to prevent post-reset false edges) with a phase-aligned 1-cycle falling-edge strobe (`ps2_clk_fall_o`).
- **Anti-Bit-Slip 11-Bit Capture (`ps2_frame_rx`):** Captures all 11 falling edges even on a corrupted start bit (`1'b1`) so bad frames terminate cleanly on the 11-bit boundary without slipping into the next keystroke.
- **Finalize-State Invariant Validation (`ST_CHECK`):** Validates Start (`0`), LSB-first data, Odd Parity (`^shift_reg_reg[9:1] == 1'b1`), and Stop (`1`) strictly from registered flip-flops (`shift_reg_reg[10:0]`) in a dedicated 1-cycle state.
- **Bus-Idle Timeout Watchdog:** Parameterized `IDLE_TIMEOUT_CYCLES` (`16'd50000` = 1.0 ms @ 50 MHz, zero `$clog2` for portability) aborts stalled partial frames cleanly.
- **Bonus `E0` Arrow-Key Decode & Disambiguation (`ps2_event_decoder`):** 4-state FSM (`ST_NORMAL`, `ST_BREAK`, `ST_EXTENDED`, `ST_EXT_BREAK`) decoding `E0 75/72/6B/74` presses and `E0 F0 ...` releases (`is_extended_o`, `is_arrow_o`, `arrow_dir_o[1:0]`), while ensuring non-extended keys sharing the same scan byte (e.g., numpad `75`) report `is_extended_o=0, is_arrow_o=0` and bare/repeated `F0`/`E0` prefixes emit zero spurious events.
- **Zero-Reset Error Recovery:** Any start/parity/stop fault or mid-frame timeout immediately clears pending `F0`, `E0`, and `E0 F0` prefixes and pulses registered `error_o` for 1 cycle so the very next valid key decodes cleanly without asserting `rst`.
- **Production Verilog-2001/2005 Discipline:** Purely structural top-level wrapper (`ps2_keyboard_rx_top`), strict two-block separation (`always @*` + `always @(posedge clk)`), `output wire` driven by `_reg`, synchronous active-high `rst`, `0` SystemVerilog constructs, and `0` inferred latches.

---

## Architecture & Circuit Diagram

<p align="center">
  <img src="docs/circuit_diagram.jpg" alt="ps2_keyboard_rx_top Structural RTL Circuit Diagram showing ps2_sync_edge, ps2_frame_rx, and ps2_event_decoder" width="100%">
</p>

*Architecture note: In [`rtl/ps2_keyboard_rx_top.v`](rtl/ps2_keyboard_rx_top.v), `frame_error` routes through `ps2_event_decoder` (`frame_error_i`) so any pending `F0`/`E0` prefix state is cleared before emitting the registered `error_o` pulse.*

| Stage | Module | Role | Documentation |
| :---: | :--- | :--- | :--- |
| **1** | [`ps2_sync_edge`](rtl/ps2_sync_edge.v) | 2-FF CDC synchronizers + 1-cycle `ps2_clk_fall_o` strobe | [architecture.md](docs/architecture.md) |
| **2** | [`ps2_frame_rx`](rtl/ps2_frame_rx.v) | 11-bit SIPO, start/odd-parity/stop validation, idle timeout | [design_intent.md](docs/design_intent.md) |
| **3** | [`ps2_event_decoder`](rtl/ps2_event_decoder.v) | Set 2 FSM (`F0` break + bonus `E0` arrows + prefix clear) | [requirement.md](docs/requirement.md) |
| **Top** | [`ps2_keyboard_rx_top`](rtl/ps2_keyboard_rx_top.v) | Structural `.port(wire)` wrapper integrating Stages 1–3 | [constraints.md](docs/constraints.md) |

Additional project references: [Final Architecture & Waveform Deck (PDF)](docs/RTL_RUSH_PS2_Final.pdf) · [Project Plan Slides (PPTX)](PS2_Keyboard_Receiver_Plan.pptx).

---

## Top-Level Interface (`ps2_keyboard_rx_top`)

### Parameters

| Parameter | Default | Description |
| :--- | :---: | :--- |
| `TIMEOUT_WIDTH` | `16` | Bit width of the mid-frame idle timeout counter |
| `IDLE_TIMEOUT_CYCLES` | `16'd50000` | Max `clk` cycles between falling edges mid-frame (1.0 ms @ 50 MHz) |

### Ports

| Port | Direction | Width | Reset | Description |
| :--- | :--- | :---: | :---: | :--- |
| `clk` | `input wire` | 1 | — | System clock (50 MHz nominal) |
| `rst` | `input wire` | 1 | — | Synchronous active-high reset |
| `ps2_clk_i` | `input wire` | 1 | — | Asynchronous PS/2 clock (idle HIGH) |
| `ps2_data_i` | `input wire` | 1 | — | Asynchronous PS/2 serial data (idle HIGH) |
| `event_valid_o` | `output wire` | 1 | `1'b0` | 1-cycle pulse on decoded key press or release |
| `scan_code_o` | `output wire` | 8 | `8'h00` | Decoded 8-bit Scan Code Set 2 byte |
| `is_release_o` | `output wire` | 1 | `1'b0` | `0` = press (make), `1` = `F0` release (break) |
| `is_extended_o` | `output wire` | 1 | `1'b0` | Bonus: `1` = `E0`-prefixed extended key |
| `is_arrow_o` | `output wire` | 1 | `1'b0` | Bonus: `1` = `E0` arrow (`75` Up, `72` Down, `6B` Left, `74` Right) |
| `arrow_dir_o` | `output wire` | 2 | `2'd0` | Bonus: `2'd0`=UP, `2'd1`=DOWN, `2'd2`=LEFT, `2'd3`=RIGHT |
| `error_o` | `output wire` | 1 | `1'b0` | 1-cycle pulse on bad start/parity/stop or mid-frame timeout |

### Verilog-2001 Instantiation Example

```verilog
ps2_keyboard_rx_top #(
    .TIMEOUT_WIDTH       (16),
    .IDLE_TIMEOUT_CYCLES (16'd50000)
) u_ps2_rx (
    .clk           (sys_clk),
    .rst           (sys_rst),
    .ps2_clk_i     (ps2_clk_pin),
    .ps2_data_i    (ps2_data_pin),
    .event_valid_o (kbd_event_valid),
    .scan_code_o   (kbd_scan_code),
    .is_release_o  (kbd_is_release),
    .is_extended_o (kbd_is_extended),
    .is_arrow_o    (kbd_is_arrow),
    .arrow_dir_o   (kbd_arrow_dir),
    .error_o       (kbd_error)
);
```

---

## Quick Start

> **Prerequisites:** **Icarus Verilog** (`0.9.7+` with `iverilog` and `vvp` on `PATH`) and **GTKWave** (optional for waveform viewing).

Clone the repo, compile with strict `-g2005 -Wall`, and run the full system testbench:

**Windows PowerShell:**
```powershell
git clone https://github.com/aksjc2023-code/RTL-RUSH-PS2.git; cd RTL-RUSH-PS2
iverilog -g2005 -Wall -o logs/tb_ps2_keyboard_rx_top.vvp rtl/ps2_sync_edge.v rtl/ps2_frame_rx.v rtl/ps2_event_decoder.v rtl/ps2_keyboard_rx_top.v tb/tb_ps2_keyboard_rx_top.v
if ($LASTEXITCODE -eq 0) { vvp logs/tb_ps2_keyboard_rx_top.vvp }
```

**Windows Command Prompt (`cmd.exe`):**
```bat
git clone https://github.com/aksjc2023-code/RTL-RUSH-PS2.git && cd RTL-RUSH-PS2
iverilog -g2005 -Wall -o logs\tb_ps2_keyboard_rx_top.vvp rtl\ps2_sync_edge.v rtl\ps2_frame_rx.v rtl\ps2_event_decoder.v rtl\ps2_keyboard_rx_top.v tb\tb_ps2_keyboard_rx_top.v && vvp logs\tb_ps2_keyboard_rx_top.vvp
```

**Linux / macOS (Bash):**
```bash
git clone https://github.com/aksjc2023-code/RTL-RUSH-PS2.git && cd RTL-RUSH-PS2
iverilog -g2005 -Wall -o logs/tb_ps2_keyboard_rx_top.vvp rtl/ps2_sync_edge.v rtl/ps2_frame_rx.v rtl/ps2_event_decoder.v rtl/ps2_keyboard_rx_top.v tb/tb_ps2_keyboard_rx_top.v && vvp logs/tb_ps2_keyboard_rx_top.vvp
```

**Expected Console Output (tail):**
```text
[PASS] Test 6: 50-op randomized stress & fault-recovery suite passed
============================================================
  Summary: Passed=28, Failed=0
  ALL TESTS PASSED
============================================================
```

Optional Yosys synthesis check:
```bash
yosys -p "read_verilog rtl/ps2_sync_edge.v rtl/ps2_frame_rx.v rtl/ps2_event_decoder.v rtl/ps2_keyboard_rx_top.v; synth -top ps2_keyboard_rx_top; stat"
```

---

## Verified Simulation Results & Waveform Proof

All 4 testbenches compile with **0 warnings / 0 errors** under `iverilog -g2005 -Wall` (Icarus Verilog `0.9.7`) and pass **73 / 73** self-checking assertions:

| Suite | Scope | Warnings | Passed | Log |
| :--- | :--- | :---: | :---: | :--- |
| [`tb_ps2_sync_edge`](tb/tb_ps2_sync_edge.v) | 2-FF CDC, idle-HIGH reset, edge detect | `0` | **8 / 8** | [sim_part1_sync_edge.log](logs/sim_part1_sync_edge.log) |
| [`tb_ps2_frame_rx`](tb/tb_ps2_frame_rx.v) | 11-bit SIPO, parity/start/stop, timeout | `0` | **14 / 14** | [sim_part2_frame_rx.log](logs/sim_part2_frame_rx.log) |
| [`tb_ps2_event_decoder`](tb/tb_ps2_event_decoder.v) | Set 2 `F0` break, `E0` arrows, error clear | `0` | **23 / 23** | [sim_part3_event_decoder.log](logs/sim_part3_event_decoder.log) |
| [`tb_ps2_keyboard_rx_top`](tb/tb_ps2_keyboard_rx_top.v) | `1C -> F0 -> 1C` demo, fault recovery, `E0` arrows, 50-op random stress (64 events, 17 faults) | `0` | **28 / 28** | [sim_part5_top.log](logs/sim_part5_top.log) |

<p align="center">
  <img src="docs/waveforms_verified.png" alt="Verified PS/2 Receiver Simulation Waveforms from logs/tb_ps2_keyboard_rx_top.vcd" width="100%">
</p>

- **Panel 1 (Mandatory Acceptance Demo):** `1C` press (`rel=0`), silent bare `F0` prefix (`0` events), and `1C` release (`rel=1`).
- **Panel 2 (Mandatory Error Recovery):** Bad-parity frame asserts `error_o=1` with `0` events, immediately followed by valid `1C` recovery without asserting `rst`.
- **Panel 3 (Bonus Mixed Sequence):** `E0 75` Up Arrow press (`ext=1, arr=1`), ordinary `1C` press (`ext=0, arr=0`), and `E0 F0 75` Up Arrow release (`rel=1, ext=1, arr=1`).

To inspect raw VCD signals interactively (`gtkwave logs/tb_ps2_keyboard_rx_top.vcd`), view: `clk`, `rst`, `ps2_clk_i`, `ps2_data_i`, `event_valid_o`, `scan_code_o` *(Hex)*, `is_release_o`, `is_extended_o`, `is_arrow_o`, `arrow_dir_o`, `error_o`.

---

## Scope & Known Limitations

- **Receive-Only IP:** Implements host-side PS/2 reception only; bidirectional host-to-keyboard TX (e.g., LED or typematic rate commands) is out of scope.
- **Scan Code Set 2 Coverage:** Supports ordinary 1-byte keys, `F0` break sequences, and `E0` extended sequences; the 8-byte `E1` Pause/Break sequence is not decoded.
- **Inter-Edge Clock Spacing:** Assumes `>= 2` system `clk` cycles between consecutive `ps2_clk_i` falling edges so the 1-cycle `ST_CHECK` finalize state completes cleanly (standard 10–16.7 kHz PS/2 on a 50 MHz clock provides `>= 3,000` cycles per bit).
