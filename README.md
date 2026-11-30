<p align="center">
  <img src="docs/cover_banner.jpg" alt="PS/2 Keyboard Receiver FPGA/Verilog RTL Architecture Pipeline Banner" width="100%">
</p>

# PS/2 Keyboard Receiver

A modular, synthesizable **Verilog-2001 / Verilog-2005** PS/2 keyboard receiver IP that turns raw serial keyboard signals into clean, glitch-free key press and release events—including full **`E0`-prefixed arrow-key** support, automatic **zero-reset error recovery**, and **73/73** passing test assertions (`0` compiler warnings).

![HDL](https://img.shields.io/badge/HDL-Verilog--2001%20%2F%202005-blue)
![Tests](https://img.shields.io/badge/Tests-73%2F73%20passing-brightgreen)
![Warnings](https://img.shields.io/badge/iverilog%20--Wall-0%20warnings-brightgreen)
[![Release](https://img.shields.io/badge/Release-v1.0--eval-orange)](https://github.com/aksjc2023-code/RTL-RUSH-PS2/releases/tag/v1.0-eval)

---

## What's Implemented

- **Safe Async Input Sampling (`ps2_sync_edge`):** 2-flip-flop synchronizers on `ps2_clk_i` and `ps2_data_i` (reset HIGH to `1'b1` to match idle PS/2 lines) plus a 1-cycle falling-edge pulse (`ps2_clk_fall_o`).
- **11-Bit Frame Capture & Validation (`ps2_frame_rx`):** Captures Start (`0`), 8 LSB-first data bits, Odd Parity (`^{data, parity} == 1`), and Stop (`1`) inside a registered check state (`ST_CHECK`). Captures all 11 edges even on a bad start bit to prevent bit-slip.
- **Bus-Idle Timeout Watchdog:** Parameterized counter (`IDLE_TIMEOUT_CYCLES = 16'd50000`, 1.0 ms @ 50 MHz) aborts stalled partial frames so a stray clock glitch never hangs the receiver.
- **Scan Code Set 2 & Bonus `E0` Arrow Decoder (`ps2_event_decoder`):**
  - Decodes ordinary 1-byte presses (`is_release_o = 0`) and `F0` releases (`is_release_o = 1`), emitting a 1-cycle `event_valid_o` pulse and suppressing bare or repeated `F0`/`E0` prefixes.
  - **Bonus Arrow Keys:** Decodes `E0 75` (Up `2'd0`), `E0 72` (Down `2'd1`), `E0 6B` (Left `2'd2`), and `E0 74` (Right `2'd3`) presses/releases (`is_extended_o`, `is_arrow_o`, `arrow_dir_o`), while non-extended keys sharing the same scan byte (e.g., numpad `75`) keep `is_extended_o = 0` and `is_arrow_o = 0`.
- **Zero-Reset Error Recovery:** Any framing, parity, or timeout error immediately clears pending `F0`/`E0` prefixes and pulses `error_o` for 1 cycle so the next keystroke decodes cleanly without asserting `rst`.
- **Clean RTL Standards:** Purely structural top-level wrapper (`ps2_keyboard_rx_top`), two-block `always @*` / `always @(posedge clk)` design, `output wire` driven by registers, synchronous active-high `rst`, `0` SystemVerilog constructs, and `0` inferred latches.

---

## Architecture & Circuit Diagram

<p align="center">
  <img src="docs/circuit_diagram.jpg" alt="ps2_keyboard_rx_top Structural RTL Circuit Diagram" width="100%">
</p>

*Note: In [`rtl/ps2_keyboard_rx_top.v`](rtl/ps2_keyboard_rx_top.v), `frame_error` routes through `ps2_event_decoder` so pending `F0`/`E0` prefixes are cleared before pulsing `error_o`.*

| Stage | File | Purpose |
| :---: | :--- | :--- |
| **1** | [`rtl/ps2_sync_edge.v`](rtl/ps2_sync_edge.v) | 2-FF CDC synchronizers + falling-edge detector |
| **2** | [`rtl/ps2_frame_rx.v`](rtl/ps2_frame_rx.v) | 11-bit shift register, parity/start/stop check, idle timeout |
| **3** | [`rtl/ps2_event_decoder.v`](rtl/ps2_event_decoder.v) | Set 2 FSM (`F0` break, bonus `E0` arrows, error prefix clear) |
| **Top** | [`rtl/ps2_keyboard_rx_top.v`](rtl/ps2_keyboard_rx_top.v) | Structural top-level wiring (`TIMEOUT_WIDTH=16`, `IDLE_TIMEOUT_CYCLES=16'd50000`) |

**Docs & Slides:** [Architecture](docs/architecture.md) · [Requirements](docs/requirement.md) · [Design Intent](docs/design_intent.md) · [Constraints](docs/constraints.md) · [Deck (PDF)](docs/RTL_RUSH_PS2_Final.pdf) · [Slides (PPTX)](PS2_Keyboard_Receiver_Plan.pptx)

---

## Top-Level Signals (`ps2_keyboard_rx_top`)

| Port | Dir | Width | Description |
| :--- | :--- | :---: | :--- |
| `clk`, `rst` | `input wire` | 1 | System clock (50 MHz nominal) & synchronous active-high reset |
| `ps2_clk_i`, `ps2_data_i` | `input wire` | 1 | Asynchronous PS/2 clock and serial data (idle HIGH) |
| `event_valid_o` | `output wire` | 1 | 1-cycle pulse when a key press or release event is ready |
| `scan_code_o` | `output wire` | 8 | Decoded 8-bit Scan Code Set 2 byte |
| `is_release_o` | `output wire` | 1 | `0` = key press, `1` = `F0` release |
| `is_extended_o` | `output wire` | 1 | Bonus: `1` = `E0`-prefixed extended key |
| `is_arrow_o`, `arrow_dir_o` | `output wire` | 1, 2 | Bonus: `1` for `E0` arrows; `0`=UP, `1`=DOWN, `2`=LEFT, `3`=RIGHT |
| `error_o` | `output wire` | 1 | 1-cycle pulse on bad start/parity/stop or mid-frame timeout |

---

## Quick Start

**Prerequisites:** **Icarus Verilog** (`0.9.7+` with `iverilog` and `vvp` on `PATH`) and **GTKWave** (optional).

```powershell
# Windows PowerShell
git clone https://github.com/aksjc2023-code/RTL-RUSH-PS2.git; cd RTL-RUSH-PS2
iverilog -g2005 -Wall -o logs/tb_ps2_keyboard_rx_top.vvp rtl/ps2_sync_edge.v rtl/ps2_frame_rx.v rtl/ps2_event_decoder.v rtl/ps2_keyboard_rx_top.v tb/tb_ps2_keyboard_rx_top.v
if ($LASTEXITCODE -eq 0) { vvp logs/tb_ps2_keyboard_rx_top.vvp }
```

```bash
# Linux / macOS (Bash) or Windows CMD (replace / with \)
git clone https://github.com/aksjc2023-code/RTL-RUSH-PS2.git && cd RTL-RUSH-PS2
iverilog -g2005 -Wall -o logs/tb_ps2_keyboard_rx_top.vvp rtl/ps2_sync_edge.v rtl/ps2_frame_rx.v rtl/ps2_event_decoder.v rtl/ps2_keyboard_rx_top.v tb/tb_ps2_keyboard_rx_top.v && vvp logs/tb_ps2_keyboard_rx_top.vvp
```

Expected tail output: `Summary: Passed=28, Failed=0` · `ALL TESTS PASSED`.

---

## Verified Tests & Waveforms

All 4 testbenches compile with **0 warnings** (`iverilog -g2005 -Wall`) and pass **73 / 73** checks:

| Suite | What It Verifies | Passed | Log |
| :--- | :--- | :---: | :--- |
| [`tb_ps2_sync_edge`](tb/tb_ps2_sync_edge.v) | 2-FF CDC, idle-HIGH reset, falling-edge pulse | **8 / 8** | [sim_part1_sync_edge.log](logs/sim_part1_sync_edge.log) |
| [`tb_ps2_frame_rx`](tb/tb_ps2_frame_rx.v) | 11-bit capture, start/odd-parity/stop errors, timeout | **14 / 14** | [sim_part2_frame_rx.log](logs/sim_part2_frame_rx.log) |
| [`tb_ps2_event_decoder`](tb/tb_ps2_event_decoder.v) | `F0` break, `E0` arrows, error prefix clearing | **23 / 23** | [sim_part3_event_decoder.log](logs/sim_part3_event_decoder.log) |
| [`tb_ps2_keyboard_rx_top`](tb/tb_ps2_keyboard_rx_top.v) | `1C->F0->1C` demo, fault recovery, `E0` arrows, 50-op random stress (64 events, 17 faults) | **28 / 28** | [sim_part5_top.log](logs/sim_part5_top.log) |

<p align="center">
  <img src="docs/waveforms_verified.png" alt="Verified PS/2 Receiver Simulation Waveforms" width="100%">
</p>

- **Panel 1:** `1C` press (`rel=0`), silent `F0` prefix (`0` events), and `1C` release (`rel=1`).
- **Panel 2:** Bad parity pulses `error_o=1` (`0` events), then decodes `1C` cleanly without reset.
- **Panel 3:** Mixed `E0 75` Up Arrow press (`ext=1, arr=1`), ordinary `1C` press (`ext=0, arr=0`), and `E0 F0 75` release.

*(Open `logs/tb_ps2_keyboard_rx_top.vcd` in GTKWave to inspect all signals interactively.)*

---

## Scope & Assumptions

- **Receive-Only:** Host-to-keyboard bidirectional TX (e.g., LED commands) is out of scope.
- **Scan Code Set 2:** Supports ordinary 1-byte keys, `F0` break, and `E0` extended sequences (`E1` Pause/Break is not decoded).
- **Clock Spacing:** Assumes `>= 2` system `clk` cycles between consecutive `ps2_clk_i` falling edges for `ST_CHECK` (real 10–16.7 kHz PS/2 @ 50 MHz gives `>= 3,000` cycles).
