# Design, Coding & Toolchain Constraints — PS/2 Keyboard Receiver

## 1. HDL & Synthesis Constraints
- **Language Standard:** Pure synthesizable **IEEE 1364-2001 / Verilog-2005** ONLY.
- **SystemVerilog Ban:** Strictly NO SystemVerilog constructs (`logic`, `always_ff`, `always_comb`, `always_latch`, `enum`, `struct`, `typedef`, `interface`, SV assertions).
- **Compatibility Note (Icarus Verilog 0.9.7):** Avoid `$clog2` in synthesizable RTL (use explicit width parameters such as `TIMEOUT_WIDTH = 16`) so both synthesis tools and Icarus Verilog 0.9.7 compile cleanly without warnings or errors.

## 2. `vf-rtl` Coding Style & Design Rules
Derived from `.agents/skills/vf-rtl/coding_style.md` and `.agents/skills/vf-rtl/design_rules.md`:

1. **File Wrapper & Modularity:**
   - Every RTL file begins with:
     ```verilog
     `resetall
     `timescale 1ns / 1ps
     `default_nettype none
     ```
     and ends with `` `resetall ``.
   - One module per `.v` file; filename matches module name (`rtl/<module_name>.v`).
   - ASCII only, 4-space indentation (no tabs), clean comments explaining hardware intent.
2. **Naming Conventions:**
   - Modules, instances, and signals: `lower_snake_case`.
   - `parameter` and `localparam`: `ALL_CAPS`.
   - Port suffixes: `_i` for inputs, `_o` for outputs (except global `clk` and `rst`).
   - Internal registers/next-state wires: `_reg` for clocked registers, `_next` for combinational next-state logic.
3. **Reset Strategy:**
   - **Synchronous active-high reset** named `rst`.
   - Reset-first pattern inside `always @(posedge clk)`: `if (rst) begin ... end else begin ... end`.
   - No asynchronous resets (`negedge rst_n` / `posedge rst`).
4. **Two-Block Separation & Zero Latches:**
   - Separate combinational logic (`always @*` using blocking `=`) from sequential registers (`always @(posedge clk)` using non-blocking `<=`).
   - Assign default values to every `_next` signal at the top of `always @*` so **zero latches** are inferred.
   - **One `reg`, one `always` block:** Every `_reg` is driven by exactly one `always @(posedge clk)` block. Never mix `=` and `<=` in the same block.
5. **Ports, Literals & Case Statements:**
   - Verilog-2001 ANSI port list with explicit `wire` on all ports; clocks first, then `rst`, then inputs, then outputs.
   - Outputs use `output wire <port>_o` driven via `assign <port>_o = <port>_reg;` — **NEVER** `output reg`.
   - Explicit bit-widths on all numeric literals (e.g., `1'b0`, `2'd3`, `4'd10`, `8'hF0`, `16'd50000`).
   - Every `case` statement includes a `default` branch. No `casex`, `full_case`, or `parallel_case`.
   - Structural instantiation uses named port association (`.port_name(wire_name)`), one port per line.
6. **Finalize-State Invariant:**
   - Finalize states (such as frame validation in `ST_CHECK`) read **registered values (`_reg`) only**, never combinational `_next` wires.

## 3. Clocking & Timing Assumptions
- **System Clock (`clk`):** Nominal **50 MHz** (20 ns period).
- **PS/2 Interface Clock (`ps2_clk_i`):** External asynchronous keyboard clock, nominal **10–16.7 kHz** (60–100 µs period), idle HIGH (`1'b1`). Data (`ps2_data_i`) is stable around the falling edge of `ps2_clk_i`.
- **Minimum Pulse Spacing Assumption:** At least **2 system `clk` cycles** elapse between consecutive `ps2_clk_fall_i` pulses so `ps2_frame_rx` completes its 1-cycle registered `ST_CHECK` finalize state before the next frame's start bit arrives. (At 50 MHz vs. 16.7 kHz PS/2, actual spacing is >= 3,000 `clk` cycles; unit and top-level testbenches must respect >= 2 `clk` cycles between falling edges.)
- **Bus-Idle Timeout Safeguard:**
  - Parameterized via `TIMEOUT_WIDTH = 16` and `IDLE_TIMEOUT_CYCLES = 16'd50000` (1.0 ms at 50 MHz, >10x a typical PS/2 bit period of 60–100 µs).
  - Overridable at instantiation for fast testbench timeout verification (e.g., `IDLE_TIMEOUT_CYCLES = 16'd40`).
- **Interface Latency:**
  - CDC + edge detect: 2–3 `clk` cycles after `ps2_clk_i` physical falling edge (`ps2_sync_edge`).
  - Frame finalize (`ST_CHECK`): 1 `clk` cycle after the 11th falling edge (`ps2_frame_rx`).
  - Decoder output (`event_valid_o` / `error_o`): 1 `clk` cycle after `frame_valid_i` / `frame_error_i` (`ps2_event_decoder`).

## 4. Verified Local Simulation & Waveform Toolchain
Verified present on this Windows machine:
- **Compiler:** `C:\iverilog\bin\iverilog.exe` (Icarus Verilog version `0.9.7`)
- **Simulator:** `C:\iverilog\bin\vvp.exe`
- **Waveform Viewer:** `C:\iverilog\bin\gtkwave.exe`

> **Note:** `C:\iverilog\bin` is not currently on the default user `PATH`. All verification commands in Parts 1–5 will invoke these binaries explicitly or prepend `C:\iverilog\bin` to the session `PATH`.
