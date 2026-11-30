# PS/2 Keyboard Receiver (RTL RUSH 2026 — Problem 02)

A clean, modular, synthesizable **IEEE 1364-2001 (Verilog-2005)** PS/2 Scan Code Set 2 keyboard receiver implementing all mandatory requirements plus the **`E0`-prefixed arrow-key bonus**.

---

## Key Features

- **Safe Clock Domain Crossing (`ps2_sync_edge`):** Dual-flip-flop (2-FF) synchronizers on both `ps2_clk_i` and `ps2_data_i` (reset HIGH `1'b1` to match idle open-drain PS/2 lines) plus a single-cycle falling-edge strobe detector.
- **11-Bit Frame Deserializer & Validator (`ps2_frame_rx`):**
  - Captures Start (`0`), 8 Data bits (`LSB` first), Odd Parity (`^{data, parity} == 1'b1`), and Stop (`1`).
  - Captures all 11 edges even on a corrupted start bit to prevent bit-slip.
  - Parameterized **bus-idle timeout watchdog** (`IDLE_TIMEOUT_CYCLES`) aborts stalled mid-frame transfers cleanly.
  - Validates purely registered bits in `ST_CHECK` (Finalize-State Invariant).
- **Scan Code Set 2 Event Decoder (`ps2_event_decoder`):**
  - Decodes ordinary 1-byte make codes (`is_release_o = 0`) and `F0`-prefixed break releases (`is_release_o = 1`), emitting zero events on bare prefix bytes.
  - **Bonus `E0` Arrow Keys:** Decodes Up (`E0 75` -> `2'd0`), Down (`E0 72` -> `2'd1`), Left (`E0 6B` -> `2'd2`), and Right (`E0 74` -> `2'd3`) presses and `E0 F0 ...` releases, while disambiguating ordinary non-extended keys sharing the same scan byte (`is_extended_o = 0`, `is_arrow_o = 0`).
  - **Error Recovery Without Reset:** Any frame validation error or timeout immediately clears all pending `F0`/`E0` prefixes and pulses `error_o` for 1 clock cycle so the next valid frame decodes cleanly.

---

## Architecture & Directory Layout

```text
RTL RUSH/
├── rtl/
│   ├── ps2_sync_edge.v          # Stage 1: 2-FF CDC + falling-edge detector
│   ├── ps2_frame_rx.v           # Stage 2: 11-bit SIPO, parity/stop check, idle timeout
│   ├── ps2_event_decoder.v      # Stage 3: 4-state Set 2 FSM (F0 + bonus E0 arrows)
│   └── ps2_keyboard_rx_top.v    # Stage 4: Purely structural top-level wrapper
├── tb/
│   ├── tb_ps2_sync_edge.v       # Unit testbench for Stage 1
│   ├── tb_ps2_frame_rx.v        # Unit testbench for Stage 2
│   ├── tb_ps2_event_decoder.v   # Unit testbench for Stage 3
│   └── tb_ps2_keyboard_rx_top.v # Full acceptance, fault-recovery, bonus & stress TB
├── docs/
│   ├── architecture.md          # Frozen port contracts, FSM diagrams & checklist
│   ├── constraints.md           # Verilog-2001 & toolchain rules
│   ├── design_intent.md         # Architectural rationale
│   ├── requirement.md           # Problem 02 functional & acceptance spec
│   ├── waveforms_verified.png   # Rendered simulation waveform proof from VCD
│   └── RTL_RUSH_PS2_Final.pdf   # 6-page architecture & verified waveform deck
├── logs/                        # Simulation logs (.log), compiled (.vvp), waveforms (.vcd)
└── PS2_Keyboard_Receiver_Plan.pptx
```

---

## Top-Level Interface (`ps2_keyboard_rx_top`)

| Port | Direction | Width | Reset | Description |
| :--- | :--- | :---: | :---: | :--- |
| `clk` | `input wire` | 1 | — | System clock (50 MHz nominal) |
| `rst` | `input wire` | 1 | — | Synchronous active-high reset |
| `ps2_clk_i` | `input wire` | 1 | — | Asynchronous PS/2 clock (idle HIGH) |
| `ps2_data_i` | `input wire` | 1 | — | Asynchronous PS/2 serial data (idle HIGH) |
| `event_valid_o` | `output wire` | 1 | `1'b0` | 1-cycle pulse on decoded key press or release |
| `scan_code_o` | `output wire` | 8 | `8'h00` | Decoded 8-bit Scan Code Set 2 byte |
| `is_release_o` | `output wire` | 1 | `1'b0` | `0` = press, `1` = `F0` break release |
| `is_extended_o` | `output wire` | 1 | `1'b0` | Bonus: `1` = `E0`-prefixed extended key |
| `is_arrow_o` | `output wire` | 1 | `1'b0` | Bonus: `1` = `E0`-prefixed arrow (`75`/`72`/`6B`/`74`) |
| `arrow_dir_o` | `output wire` | 2 | `2'd0` | Bonus: `0`=UP, `1`=DOWN, `2`=LEFT, `3`=RIGHT |
| `error_o` | `output wire` | 1 | `1'b0` | 1-cycle pulse on bad start/parity/stop or timeout |

---

## Quick Start (Icarus Verilog & GTKWave)

Ensure Icarus Verilog (`iverilog`, `vvp`) and `gtkwave` are on your `PATH` (e.g., `C:\iverilog\bin`).

### Windows Command Prompt (`cmd.exe`)
```bat
iverilog -Wall -o logs\tb_ps2_keyboard_rx_top.vvp rtl\ps2_sync_edge.v rtl\ps2_frame_rx.v rtl\ps2_event_decoder.v rtl\ps2_keyboard_rx_top.v tb\tb_ps2_keyboard_rx_top.v && vvp logs\tb_ps2_keyboard_rx_top.vvp && gtkwave logs\tb_ps2_keyboard_rx_top.vcd
```

### Windows PowerShell
```powershell
iverilog -Wall -o logs/tb_ps2_keyboard_rx_top.vvp rtl/*.v tb/tb_ps2_keyboard_rx_top.v; if ($LASTEXITCODE -eq 0) { vvp logs/tb_ps2_keyboard_rx_top.vvp; gtkwave logs/tb_ps2_keyboard_rx_top.vcd }
```

**Recommended GTKWave Signals:** `clk`, `rst`, `ps2_clk_i`, `ps2_data_i`, `event_valid_o`, `scan_code_o` *(Data Format -> Hex)*, `is_release_o`, `is_extended_o`, `is_arrow_o`, `arrow_dir_o`, `error_o`.

---

## Verified Simulation Results

All modules compile with **0 warnings / 0 errors** under `iverilog -Wall` (Icarus Verilog `0.9.7`) and pass **73 / 73** self-checking assertions:

| Suite | Scope | Warnings | Passed | Failed | Log |
| :--- | :--- | :---: | :---: | :---: | :--- |
| `tb_ps2_sync_edge` | 2-FF CDC, idle-HIGH reset, edge detect | `0` | **8** | `0` | `logs/sim_part1_sync_edge.log` |
| `tb_ps2_frame_rx` | 11-bit SIPO, parity/start/stop, timeout | `0` | **14** | `0` | `logs/sim_part2_frame_rx.log` |
| `tb_ps2_event_decoder` | Set 2 `F0` break, `E0` arrows, error clear | `0` | **23** | `0` | `logs/sim_part3_event_decoder.log` |
| `tb_ps2_keyboard_rx_top` | Acceptance (`1C->F0->1C`), recovery, `E0` bonus, 50-op random stress | `0` | **28** | `0` | `logs/sim_part5_top.log` |

### Verified Waveform Proof (`logs/tb_ps2_keyboard_rx_top.vcd`)

![Verified PS/2 Receiver Waveforms](docs/waveforms_verified.png)

---

## Synthesis & Coding Standard Notes

- **Language:** Pure IEEE 1364-2001 / Verilog-2005 (`0` SystemVerilog constructs, `0` `$clog2`, `0` inferred latches, synchronous active-high `rst`, `output wire` driven from registered `_reg` values).
- **Optional FPGA Synthesis Check (Yosys on Linux/CI):**
  ```bash
  yosys -p "read_verilog rtl/*.v; synth -top ps2_keyboard_rx_top; stat"
  ```
