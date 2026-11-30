# Architecture Specification — PS/2 Keyboard Receiver (Problem 02)

## 1. Project Directory Layout
```text
RTL RUSH/
├── .gitignore                      # Excludes .agents/, *.vvp, and raw *.vcd dumps
├── README.md                       # Project overview, run commands & test summary
├── PS2_Keyboard_Receiver_Plan.pptx # 8-slide project plan & team split deck
├── docs/
│   ├── requirement.md              # Functional & test specification (essential + bonus)
│   ├── constraints.md              # HDL, coding-style, timing, and toolchain rules
│   ├── design_intent.md            # Architectural rationale & Interface Lock policy
│   ├── architecture.md             # This blueprint: hierarchy, ports, FSMs, checklist
│   ├── waveforms_verified.png      # Rendered simulation waveform proof from VCD
│   └── RTL_RUSH_PS2_Final.pdf      # 6-page architecture & verified waveform deck
├── rtl/                            # Synthesizable Verilog-2001 modules (Parts 1–4)
│   ├── ps2_sync_edge.v             # Part 1
│   ├── ps2_frame_rx.v              # Part 2
│   ├── ps2_event_decoder.v         # Part 3
│   └── ps2_keyboard_rx_top.v       # Part 4
├── tb/                             # Self-checking Verilog testbenches (Parts 1–3, 5)
│   ├── tb_ps2_sync_edge.v          # Part 1
│   ├── tb_ps2_frame_rx.v           # Part 2
│   ├── tb_ps2_event_decoder.v      # Part 3
│   └── tb_ps2_keyboard_rx_top.v    # Part 5
└── logs/                           # Simulation logs & generated waveform dumps
```

---

## 2. System Block Diagram

```text
   Async PS/2 Bus                                  System Clock Domain (clk, rst)
  ================      =================================================================================
                        |                              ps2_keyboard_rx_top                              |
                        |                                                                               |
                        |   +---------------+       +----------------+       +---------------------+    |
  ps2_clk_i  ---------->|   |               |       |                |       |                     |--->| event_valid_o
                        |   | ps2_sync_edge |       |  ps2_frame_rx  |       |  ps2_event_decoder  |--->| scan_code_o[7:0]
  ps2_data_i ---------->|   |  (2-FF CDC +  |       | (11-bit shift, |       |  (4-state Set 2 FSM |--->| is_release_o
                        |   |  Fall Detect) |       |  odd parity,   |       |   F0 break + Bonus  |--->| is_extended_o
                        |   |               |       |  start/stop,   |       |   E0 arrow decode,  |--->| is_arrow_o
                        |   |               |       |  idle timeout) |       |   error clr prefix) |--->| arrow_dir_o[1:0]
                        |   +-------+-------+       +--------+-------+       +----------+----------+--->| error_o
                        |           |                        |                          ^               |
                        |           +-- ps2_clk_fall_o ----->|--- frame_valid_o ------->|               |
                        |           +-- ps2_data_sync_o ---->|--- frame_data_o[7:0] --->|               |
                        |           |   (ps2_clk_sync_o)     |--- frame_error_o ------->|               |
                        =================================================================================
```

---

## 3. Module Hierarchy & Part Plan

| Part | RTL Module | Testbench | Responsibility |
| :--- | :--- | :--- | :--- |
| **Part 0** | *(Docs only)* | *(None)* | Requirements, constraints, architecture, frozen interfaces, FSM tables |
| **Part 1** | `rtl/ps2_sync_edge.v` | `tb/tb_ps2_sync_edge.v` | 2-FF CDC on `ps2_clk_i` & `ps2_data_i`; 1-cycle `ps2_clk_fall_o` detector |
| **Part 2** | `rtl/ps2_frame_rx.v` | `tb/tb_ps2_frame_rx.v` | 11-bit LSB-first shift register, start/odd-parity/stop validation, idle timeout |
| **Part 3** | `rtl/ps2_event_decoder.v` | `tb/tb_ps2_event_decoder.v` | Scan Code Set 2 FSM (`F0` break, bonus `E0` arrows, error prefix clearing) |
| **Part 4** | `rtl/ps2_keyboard_rx_top.v` | *(Compile/lint check)* | Structural top-level wrapper using explicit `.port(wire)` wiring |
| **Part 5** | *(All RTL)* | `tb/tb_ps2_keyboard_rx_top.v` | Full acceptance + error recovery + bonus mixed-sequence testbench + VCD/GTKWave |

---

## 4. Frozen Interface Lock (Ports & Parameters)

> All clocks are `clk` (50 MHz nominal, rising-edge triggered) with synchronous active-high reset `rst`. All outputs use `output wire` driven by registered internal `_reg` signals unless explicitly noted.

### 4.1 `ps2_keyboard_rx_top` (Top-Level IP Core)

**Parameters:**
- `TIMEOUT_WIDTH = 16` (width of idle timeout counter)
- `IDLE_TIMEOUT_CYCLES = 16'd50000` (1.0 ms @ 50 MHz; max cycles allowed between falling edges mid-frame)

| Port | Dir | Width | Domain | Protocol / Lifetime | Reset Value | Description |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `clk` | `input wire` | 1 | `clk` | System clock | — | 50 MHz system clock |
| `rst` | `input wire` | 1 | `clk` | Synchronous active-high | — | Active-high synchronous reset |
| `ps2_clk_i` | `input wire` | 1 | Async (`ps2_clk`) | External async (idle HIGH) | — | Asynchronous PS/2 keyboard clock |
| `ps2_data_i` | `input wire` | 1 | Async (`ps2_clk`) | External async (idle HIGH) | — | Asynchronous PS/2 serial data |
| `event_valid_o` | `output wire` | 1 | `clk` | `single_cycle` pulse | `1'b0` | Pulses HIGH for 1 `clk` cycle on valid key press/release |
| `scan_code_o` | `output wire` | 8 | `clk` | `hold_until_used` (registered) | `8'h00` | Decoded 8-bit Scan Code Set 2 byte (held until next event) |
| `is_release_o` | `output wire` | 1 | `clk` | `hold_until_used` (registered) | `1'b0` | `0` = key press (make), `1` = key release (`F0` break) |
| `is_extended_o` | `output wire` | 1 | `clk` | `hold_until_used` (registered) | `1'b0` | `1` = `E0`-prefixed extended key (bonus), `0` = ordinary key |
| `is_arrow_o` | `output wire` | 1 | `clk` | `hold_until_used` (registered) | `1'b0` | `1` = `E0`-prefixed arrow key (`75`/`72`/`6B`/`74`), else `0` |
| `arrow_dir_o` | `output wire` | 2 | `clk` | `hold_until_used` (registered) | `2'd0` | `2'd0`=UP, `2'd1`=DOWN, `2'd2`=LEFT, `2'd3`=RIGHT (valid when `is_arrow_o=1`) |
| `error_o` | `output wire` | 1 | `clk` | `single_cycle` pulse | `1'b0` | Pulses HIGH for 1 `clk` cycle on frame error or mid-frame timeout |

---

### 4.2 `ps2_sync_edge` (Part 1 — Input Sampling & CDC)

| Port | Dir | Width | Domain | Protocol / Lifetime | Reset Value | Description |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `clk` | `input wire` | 1 | `clk` | System clock | — | System clock |
| `rst` | `input wire` | 1 | `clk` | Synchronous active-high | — | Active-high synchronous reset |
| `ps2_clk_i` | `input wire` | 1 | Async | External async | — | Raw asynchronous PS/2 clock |
| `ps2_data_i` | `input wire` | 1 | Async | External async | — | Raw asynchronous PS/2 data |
| `ps2_clk_sync_o` | `output wire` | 1 | `clk` | Level (2-FF synced) | `1'b1` | Synchronized PS/2 clock (reset HIGH to match idle bus) |
| `ps2_data_sync_o` | `output wire` | 1 | `clk` | Level (2-FF synced) | `1'b1` | Synchronized PS/2 data (reset HIGH to match idle bus) |
| `ps2_clk_fall_o` | `output wire` | 1 | `clk` | `single_cycle` pulse | `1'b0` | 1-cycle pulse on falling edge of synchronized `ps2_clk` (`sync2 & ~sync1`) |

> **Latency Note:** A falling edge on `ps2_clk_i` produces `ps2_clk_fall_o = 1'b1` after the 2-FF synchronizer settles, aligned with `ps2_data_sync_o` (which passed through an identical 2-FF stage so clock and data stay phase-aligned).

---

### 4.3 `ps2_frame_rx` (Part 2 — 11-Bit Frame Deserializer & Validator)

**Parameters:**
- `TIMEOUT_WIDTH = 16`
- `IDLE_TIMEOUT_CYCLES = 16'd50000`

| Port | Dir | Width | Domain | Protocol / Lifetime | Reset Value | Description |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `clk` | `input wire` | 1 | `clk` | System clock | — | System clock |
| `rst` | `input wire` | 1 | `clk` | Synchronous active-high | — | Active-high synchronous reset |
| `ps2_clk_fall_i` | `input wire` | 1 | `clk` | `pulse` (from `ps2_sync_edge`) | — | Sample strobe on synchronized `ps2_clk` falling edge |
| `ps2_data_sync_i` | `input wire` | 1 | `clk` | Level (from `ps2_sync_edge`) | — | Synchronized serial data bit aligned with `ps2_clk_fall_i` |
| `frame_valid_o` | `output wire` | 1 | `clk` | `single_cycle` pulse | `1'b0` | 1-cycle pulse when an 11-bit frame passes start, parity, and stop checks |
| `frame_data_o` | `output wire` | 8 | `clk` | `hold_until_used` (registered) | `8'h00` | Validated 8-bit payload `shift_reg[8:1]` |
| `frame_error_o` | `output wire` | 1 | `clk` | `single_cycle` pulse | `1'b0` | 1-cycle pulse when start/parity/stop check fails or mid-frame timeout expires |

---

### 4.4 `ps2_event_decoder` (Part 3 — Scan-Code Event Decoder FSM)

| Port | Dir | Width | Domain | Protocol / Lifetime | Reset Value | Description |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `clk` | `input wire` | 1 | `clk` | System clock | — | System clock |
| `rst` | `input wire` | 1 | `clk` | Synchronous active-high | — | Active-high synchronous reset |
| `frame_valid_i` | `input wire` | 1 | `clk` | `pulse` | — | 1-cycle strobe indicating `frame_data_i` is valid |
| `frame_data_i` | `input wire` | 8 | `clk` | `hold_until_used` | — | Received 8-bit Scan Code Set 2 byte |
| `frame_error_i` | `input wire` | 1 | `clk` | `pulse` | — | 1-cycle strobe indicating damaged frame or timeout |
| `event_valid_o` | `output wire` | 1 | `clk` | `single_cycle` pulse | `1'b0` | 1-cycle pulse on decoded press/release key event |
| `scan_code_o` | `output wire` | 8 | `clk` | `hold_until_used` (registered) | `8'h00` | Decoded key scan code |
| `is_release_o` | `output wire` | 1 | `clk` | `hold_until_used` (registered) | `1'b0` | `0` = press, `1` = release |
| `is_extended_o` | `output wire` | 1 | `clk` | `hold_until_used` (registered) | `1'b0` | `1` = `E0`-prefixed extended key, `0` = ordinary key |
| `is_arrow_o` | `output wire` | 1 | `clk` | `hold_until_used` (registered) | `1'b0` | `1` = `E0`-prefixed arrow key (`75`/`72`/`6B`/`74`), else `0` |
| `arrow_dir_o` | `output wire` | 2 | `clk` | `hold_until_used` (registered) | `2'd0` | `2'd0`=UP, `2'd1`=DOWN, `2'd2`=LEFT, `2'd3`=RIGHT |
| `error_o` | `output wire` | 1 | `clk` | `single_cycle` pulse | `1'b0` | Registered 1-cycle pulse mirroring `frame_error_i` |

---

## 5. FSM State Diagrams & Transition Tables

### 5.1 `ps2_frame_rx` FSM (3 States)

```text
                    ps2_clk_fall_i
               +------------------------+
               |   (shift bit 0 in,     |
               |    bit_cnt <= 4'd1)    v
          +---------+               +---------+
   rst -->| ST_IDLE |<--------------| ST_RECV |<--+  ps2_clk_fall_i & bit_cnt < 10
          |  (2'd0) |  timeout      |  (2'd1) |---+  (shift right, bit_cnt <= bit_cnt + 1)
          +----+----+  (frame_err)  +----+----+
               ^                         |
               |                         | ps2_clk_fall_i & bit_cnt == 10
               |   unconditional         v (shift bit 10 in)
               |   (emit valid/err) +----------+
               +--------------------| ST_CHECK |
                                    |  (2'd2)  |
                                    +----------+
```

**11-Bit Shift Register Bit Map (after bit 10 shifts in):**
Because bits arrive LSB-first and shift right (`{ps2_data_sync_i, shift_reg[10:1]}`):
- `shift_reg[0]` = **Start bit** (expected `1'b0`)
- `shift_reg[8:1]` = **Data byte `d[7:0]`** (`shift_reg[1]=d0`, `shift_reg[8]=d7`)
- `shift_reg[9]` = **Odd-parity bit** (`^shift_reg[9:1]` expected `1'b1`)
- `shift_reg[10]` = **Stop bit** (expected `1'b1`)

| Current State | Condition | Next State | Action / Registered Output |
| :--- | :--- | :--- | :--- |
| `ST_IDLE (2'd0)` | `ps2_clk_fall_i == 1'b0` | `ST_IDLE` | `bit_cnt_reg <= 4'd0`, `timeout_cnt_reg <= 0` |
| `ST_IDLE (2'd0)` | `ps2_clk_fall_i == 1'b1` | `ST_RECV` | Shift `{ps2_data_sync_i, shift_reg[10:1]}`, `bit_cnt_reg <= 4'd1`, `timeout_cnt_reg <= 0` |
| `ST_RECV (2'd1)` | `ps2_clk_fall_i == 1'b1 && bit_cnt_reg < 4'd10` | `ST_RECV` | Shift right, `bit_cnt_reg <= bit_cnt_reg + 4'd1`, `timeout_cnt_reg <= 0` |
| `ST_RECV (2'd1)` | `ps2_clk_fall_i == 1'b1 && bit_cnt_reg == 4'd10` | `ST_CHECK` | Shift 11th bit right, `bit_cnt_reg <= 4'd0`, `timeout_cnt_reg <= 0` |
| `ST_RECV (2'd1)` | `!ps2_clk_fall_i && timeout_cnt_reg == IDLE_TIMEOUT_CYCLES - 1` | `ST_IDLE` | `frame_error_reg <= 1'b1`, `bit_cnt_reg <= 4'd0`, `timeout_cnt_reg <= 0` |
| `ST_RECV (2'd1)` | `!ps2_clk_fall_i && timeout_cnt_reg < IDLE_TIMEOUT_CYCLES - 1` | `ST_RECV` | `timeout_cnt_reg <= timeout_cnt_reg + 1` |
| `ST_CHECK (2'd2)` | `(shift_reg[0] == 1'b0) && (^shift_reg[9:1] == 1'b1) && (shift_reg[10] == 1'b1)` | `ST_IDLE` | `frame_valid_reg <= 1'b1`, `frame_data_reg <= shift_reg[8:1]` |
| `ST_CHECK (2'd2)` | Validation check fails (bad start, parity, or stop) | `ST_IDLE` | `frame_error_reg <= 1'b1` (`frame_valid_reg <= 1'b0`) |

---

### 5.2 `ps2_event_decoder` FSM (4 States — Essential + Bonus)

```text
                                 frame_error_i (from ANY state)
                       =================================================> ST_NORMAL
                       (clears all prefixes, error_o <= 1, no event)

                 frame_valid & F0                             key != F0, E0
          +----------------------------+               +------------------------+
          v                            |               |  (event_valid=1,       |
    +-----------+  key != F0, E0   +-----------+       |   is_release=1,        |
    | ST_BREAK  |----------------->| ST_NORMAL |<------+   is_extended=1)       |
    |  (2'd1)   |  (event_valid=1, |  (2'd0)   |<--+                            |
    +-----------+   is_release=1,  +-----+-----+   | key != F0, E0              |
                    is_extended=0)       |         | (event_valid=1,            |
                                         | E0      |  is_release=0,             |
                                         v         |  is_extended=0)            |
                                   +-----------+---+                            |
                                   |ST_EXTENDED|-------+                        |
                                   |  (2'd2)   |       | key != F0, E0          |
                                   +-----+-----+       | (event_valid=1,        |
                                         |             |  is_release=0,         |
                                         | F0          |  is_extended=1)        |
                                         v             |                        |
                                   +-----------+       |                        |
                                   |ST_EXT_BRK |-------+                        |
                                   |  (2'd3)   |                                |
                                   +-----------+  (also returns to ST_NORMAL    |
                                                   on key != F0, E0)            v
                                                                           ST_NORMAL
```

| Current State | Input Event | Next State | Outputs & Side Effects |
| :--- | :--- | :--- | :--- |
| **Any State** | `frame_error_i == 1'b1` | `ST_NORMAL (2'd0)` | `error_reg <= 1'b1`, `event_valid_reg <= 1'b0` (clears all pending `F0`/`E0` prefixes) |
| `ST_NORMAL (2'd0)` | `frame_valid_i && frame_data_i == 8'hF0` | `ST_BREAK (2'd1)` | Prefix remembered; `event_valid_reg <= 1'b0` |
| `ST_NORMAL (2'd0)` | `frame_valid_i && frame_data_i == 8'hE0` | `ST_EXTENDED (2'd2)` | Prefix remembered; `event_valid_reg <= 1'b0` |
| `ST_NORMAL (2'd0)` | `frame_valid_i && other byte` | `ST_NORMAL (2'd0)` | `event_valid_reg <= 1'b1`, `scan_code_reg <= frame_data_i`, `is_release=0`, `is_extended=0`, `is_arrow=0` |
| `ST_BREAK (2'd1)` | `frame_valid_i && frame_data_i == 8'hF0` | `ST_BREAK (2'd1)` | Hold break prefix; `event_valid_reg <= 1'b0` |
| `ST_BREAK (2'd1)` | `frame_valid_i && frame_data_i == 8'hE0` | `ST_EXTENDED (2'd2)` | Resync to extended prefix; `event_valid_reg <= 1'b0` |
| `ST_BREAK (2'd1)` | `frame_valid_i && other byte` | `ST_NORMAL (2'd0)` | `event_valid_reg <= 1'b1`, `scan_code_reg <= frame_data_i`, `is_release=1`, `is_extended=0`, `is_arrow=0` |
| `ST_EXTENDED (2'd2)` | `frame_valid_i && frame_data_i == 8'hF0` | `ST_EXT_BREAK (2'd3)` | Extended break prefix; `event_valid_reg <= 1'b0` |
| `ST_EXTENDED (2'd2)` | `frame_valid_i && frame_data_i == 8'hE0` | `ST_EXTENDED (2'd2)` | Hold extended prefix; `event_valid_reg <= 1'b0` |
| `ST_EXTENDED (2'd2)` | `frame_valid_i && other byte` | `ST_NORMAL (2'd0)` | `event_valid_reg <= 1'b1`, `scan_code_reg <= frame_data_i`, `is_release=0`, `is_extended=1`, arrow decoded |
| `ST_EXT_BREAK (2'd3)` | `frame_valid_i && frame_data_i == 8'hF0` | `ST_EXT_BREAK (2'd3)` | Hold extended break; `event_valid_reg <= 1'b0` |
| `ST_EXT_BREAK (2'd3)` | `frame_valid_i && frame_data_i == 8'hE0` | `ST_EXTENDED (2'd2)` | Resync to extended prefix; `event_valid_reg <= 1'b0` |
| `ST_EXT_BREAK (2'd3)` | `frame_valid_i && other byte` | `ST_NORMAL (2'd0)` | `event_valid_reg <= 1'b1`, `scan_code_reg <= frame_data_i`, `is_release=1`, `is_extended=1`, arrow decoded |

**Bonus Arrow-Key Combinational Decode (Active ONLY when in `ST_EXTENDED` or `ST_EXT_BREAK`):**
| Extended Byte (`E0` Active) | Key | `is_extended_o` | `is_arrow_o` | `arrow_dir_o` |
| :--- | :--- | :---: | :---: | :---: |
| `8'h75` | Up Arrow | `1'b1` | `1'b1` | `2'd0` (`DIR_UP`) |
| `8'h72` | Down Arrow | `1'b1` | `1'b1` | `2'd1` (`DIR_DOWN`) |
| `8'h6B` | Left Arrow | `1'b1` | `1'b1` | `2'd2` (`DIR_LEFT`) |
| `8'h74` | Right Arrow | `1'b1` | `1'b1` | `2'd3` (`DIR_RIGHT`) |
| Any other extended byte | Other `E0` key | `1'b1` | `1'b0` | `2'd0` |
| Any byte without `E0` (`ST_NORMAL`/`ST_BREAK`) | Ordinary key | `1'b0` | `1'b0` | `2'd0` |

---

## 6. Essential + Bonus Feature & Acceptance Checklist

| ID | Category | Requirement from RTL RUSH 2026 PDF (pp. 5–6) | Implementing Module | Verified In |
| :--- | :--- | :--- | :--- | :--- |
| **REQ-01** | Essential | 2-FF synchronize `ps2_clk_i` and `ps2_data_i` to system `clk` | `ps2_sync_edge` | Part 1 & Part 5 |
| **REQ-02** | Essential | Detect falling edge of synchronized `ps2_clk_i` & sample 1 data bit | `ps2_sync_edge` | Part 1 & Part 5 |
| **REQ-03** | Essential | Receive 11-bit frame (start `0`, 8 data bits LSB-first, odd parity, stop `1`) | `ps2_frame_rx` | Part 2 & Part 5 |
| **REQ-04** | Essential | Discard damaged frame, clear pending prefix (`F0`/`E0`), pulse `error_o` | `ps2_frame_rx` + `ps2_event_decoder` | Part 2, 3, 5 |
| **REQ-05** | Essential | Recover without reset after a damaged frame | `ps2_frame_rx` + `ps2_event_decoder` | Part 2, 3, 5 |
| **REQ-06** | Robustness | Bus-idle timeout safeguard if a serial frame stalls mid-transfer | `ps2_frame_rx` | Part 2 & Part 5 |
| **REQ-07** | Essential | Decode ordinary 1-byte Set 2 press & `F0`-prefixed release sequences | `ps2_event_decoder` | Part 3 & Part 5 |
| **REQ-08** | Essential | Remember `F0` until next valid byte; prefix alone emits NO event | `ps2_event_decoder` | Part 3 & Part 5 |
| **REQ-09** | Essential | Output `scan_code_o`, `is_release_o`, and 1-cycle `event_valid_o` pulse | `ps2_event_decoder` -> top | Part 3 & Part 5 |
| **REQ-10** | Acceptance | Drive `1C, F0, 1C` -> exactly 2 events (`1C` press, then `1C` release) | Full pipeline | Part 5 |
| **REQ-11** | Acceptance | Bad-parity frame then valid press -> 1 error, 0 damaged events, valid press OK | Full pipeline | Part 5 |
| **REQ-12** | Bonus | Decode press & release for `E0`-prefixed arrow keys (`75`,`72`,`6B`,`74`) | `ps2_event_decoder` | Part 3 & Part 5 |
| **REQ-13** | Bonus | Distinguish `E0` arrows from non-extended keys with same byte (`is_extended_o`, `is_arrow_o`, `arrow_dir_o`) | `ps2_event_decoder` | Part 3 & Part 5 |
| **REQ-14** | Bonus | Mixed sequence test (arrow keys + ordinary keys) + trace + VCD waveform | `tb_ps2_keyboard_rx_top` | Part 5 |
