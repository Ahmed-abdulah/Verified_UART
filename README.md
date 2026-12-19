# UART (8N1, 9600 baud) — RTL design and two verification approaches

A small UART with a transmitter, a receiver and a baud-rate generator, written in Verilog.
The design is verified in two ways:

1. **Directed, self-checking Verilog testbenches**, one per block plus one for the whole UART.
2. **A layered, class-based SystemVerilog testbench** with randomized stimulus, a monitor, a reference model and a scoreboard.

This README explains the design, lists every signal, and shows what each verification approach checks and why both are used.

## Contents

1. [At a glance](#1-at-a-glance)
2. [Repository layout](#2-repository-layout)
3. [The design](#3-the-design)
   - [Top level](#31-top-level-uart)
   - [Baud generator](#32-baud_generator)
   - [Transmitter](#33-tx)
   - [Receiver](#34-rx)
4. [Verification approach 1: directed Verilog testbenches](#4-verification-approach-1-directed-verilog-testbenches)
5. [Verification approach 2: layered SystemVerilog testbench](#5-verification-approach-2-layered-systemverilog-testbench)
6. [Comparing the two approaches](#6-comparing-the-two-approaches)
7. [How to run](#7-how-to-run)
8. [Known limits and next steps](#8-known-limits-and-next-steps)

---

## 1. At a glance

| Item | Value |
|---|---|
| Frame format | 8N1: 1 start bit (0), 8 data bits **LSB first**, no parity, 1 stop bit (1). Line idles high. |
| System clock | 50 MHz |
| Baud rate | 9600 |
| Receiver oversampling | 16 ticks per bit |
| Reset | `rst`, **active low**, in every module |
| Receiver acknowledge | `rdy_clr`, **active high** |
| Top-level module name | `UART` |
| Sub-modules | `baud_generator` (`bg`), `tx` (`tx_dut`), `rx` (`rx_dut`) |

---

## 2. Repository layout

Actual layout of the repository:

```
UART/
├── README.md
├── docs/                         diagrams: PNG (used below) and SVG (editable source)
├── design/                       RTL modules
│   ├── baud_generator.v          baud_generator (tx_en and 16x rx_en)
│   ├── tx.v                      tx
│   ├── rx.v                      rx
│   └── uart.v                    UART (top-level internal loopback)
├── tb/                           Approach 1 (Verilog) and Approach 2 (SystemVerilog) testbenches
│   ├── baud_generator_tb.v
│   ├── tx_tb.v
│   ├── rx_tb.v                   (module tb_rx, the corner-case testbench)
│   ├── uart_tb.v
│   ├── uart_if.sv                interface
│   ├── transaction.sv
│   ├── generator.sv
│   ├── driver.sv
│   ├── monitor.sv
│   ├── ref_model.sv
│   ├── scoreboard.sv
│   ├── environment.sv
│   ├── test.sv
│   ├── uart_pkg.sv               package including all SV classes in dependency order
│   └── top.sv                    SV testbench top module
└── logs/                         recorded QuestaSim simulation logs
```

---

## 3. The design

### 3.1 Top level: `UART`

![UART top level](docs/uart_top_module_loopback_diagram.png)

The top level contains one `baud_generator`, one `tx` and one `rx`. The serial output of `tx` is wired straight into the serial input of `rx` **inside** the module (an internal loopback), so there are no serial pins at the top level. Whatever is written to `data_in` comes back out on `data_out` after one full frame.

| Port | Dir | Width | Meaning |
|---|---|---|---|
| `clk` | in | 1 | 50 MHz system clock |
| `rst` | in | 1 | Reset, active low |
| `data_in` | in | 8 | Byte to transmit |
| `wr_en` | in | 1 | Request a transmission (honoured only when the transmitter is idle) |
| `rdy_clr` | in | 1 | Acknowledge: "I have read `data_out`", clears `ready` |
| `busy` | out | 1 | High while the transmitter is sending a frame |
| `ready` | out | 1 | High when the receiver holds a new byte in `data_out` |
| `data_out` | out | 8 | Last received byte |

**Typical use**

1. Put the byte on `data_in`, raise `wr_en`.
2. `busy` goes high: the transmitter accepted the byte, so lower `wr_en`.
3. About one frame later, `ready` goes high and `data_out` holds the byte.
4. Read `data_out`, then pulse `rdy_clr`. `ready` drops.
5. `busy` drops when the stop bit has been sent. The next byte can be written.

### 3.2 `baud_generator`

![Baud generator](docs/baud_generator_two_counters.png)

Two free-running counters divide the 50 MHz clock into two one-clock-wide enable pulses:

| Output | Used by | Rate | Pulse spacing |
|---|---|---|---|
| `tx_en` | `tx` | 1 pulse per bit | every **5209** clocks |
| `rx_en` | `rx` (as its `clk_en`) | 16 pulses per bit | every **326** clocks |

Parameters: `baud_rate = 9600`, `Freq = 50_000_000`, `sample = 16`.

Each counter compares against `N` and so produces a pulse every `N + 1` clocks, where `N = Freq / baud` for `tx_en` (5208) and `N = Freq / (baud * sample)` for `rx_en` (325). The spacing of 5209 and 326 is what `baud_generator_tb` checks. (The `tx_en` label in the diagram shows the compare value 5208; the real spacing is 5209.)

**How accurate is it?**

| | Clocks per bit | Baud rate | Error |
|---|---|---|---|
| Transmitter (`tx_en`) | 5209 | 9598.8 | about -0.01 % |
| Receiver (16 x 326) | 5216 | 9585.2 | about -0.15 % |

The receiver and transmitter disagree by about 0.13 %. Over a 10-bit frame that is 70 clocks, which is about 0.2 of a receiver tick. The receiver tolerates about 7 ticks, so this is negligible.

### 3.3 `tx`

![UART Tx block diagram](docs/uart_tx_block_diagram_clean.png)

| Port | Dir | Width | Meaning |
|---|---|---|---|
| `clk` | in | 1 | System clock |
| `rst` | in | 1 | Reset, active low |
| `data_in` | in | 8 | Byte to send |
| `wr_en` | in | 1 | Start request (ignored unless idle) |
| `clk_en` | in | 1 | One pulse per bit time (`tx_en` from the baud generator) |
| `busy` | out | 1 | High from accepting the write until the stop bit is done |
| `data_serial` | out | 1 | Serial output, idles at 1 |

![UART Tx FSM](docs/uart_tx_fsm_no_latch_label.png)

| State | `data_serial` | `busy` | Leaves when |
|---|---|---|---|
| IDLE | 1 | 0 | `wr_en = 1` → START |
| START | 1 | 1 | `clk_en = 1` → DATA (the start bit `0` is driven here and the bit counter is cleared) |
| DATA | data bits, LSB first | 1 | `clk_en = 1` and `counter = 8` → STOP |
| STOP | 1 | 1 | `clk_en = 1` → IDLE (`busy` drops) |

`wr_en` is ignored in every state except IDLE, so writing while busy does nothing. Every transition other than IDLE → START waits for a `clk_en` pulse, so each state lasts a whole number of bit times.

### 3.4 `rx`

![UART Rx block diagram](docs/uart_rx_block_diagram.png)

| Port | Dir | Width | Meaning |
|---|---|---|---|
| `clk` | in | 1 | System clock |
| `rst` | in | 1 | Reset, active low |
| `clk_en` | in | 1 | 16x baud tick (`rx_en` from the baud generator) |
| `rdy_clr` | in | 1 | Acknowledge, **active high**. Clears `ready`. |
| `data_serial` | in | 1 | Serial input, idles at 1 |
| `ready` | out | 1 | A new byte is waiting in `data_parallel` |
| `data_parallel` | out | 8 | Received byte (bit `i` is written when data bit `i` is sampled) |

**Internal state**

| Register | Width | Role |
|---|---|---|
| `state` | 2 | `START`, `DATA` or `STOP` |
| `sample` | 4 | Counts the 16 `clk_en` ticks of one bit, 0 to 15, wraps by itself |
| `counter` | 3 | Which data bit is being received, 0 to 7 |

#### How it works

The receiver has no clock from the transmitter. It uses the 16x tick to find the middle of every bit.

![Rx FSM](docs/uart_rx_fsm_state_diagram.png)

| State | What happens | Leaves when |
|---|---|---|
| `START` | Waits for the start bit. While `data_serial = 1`, `sample` is held at 0. Once the line goes low, `sample` counts the ticks. If the line returns high, `sample` is cleared (this filters glitches). | `sample = 15`: 16 low ticks seen → `DATA` |
| `DATA` | At `sample = 7` (the middle of the bit) the line is stored in `data_parallel[counter]`. `counter` increments at `sample = 15`. | `counter = 7` and `sample = 15` → `STOP` |
| `STOP` | At `sample = 6` (middle of the stop bit) `ready` is set, once, if the stop bit is high. | `sample = 15` → `START` |

In the state diagram, "Data out" is the `DATA` state and `index = 8` means all 8 bits are done (`counter = 7` on the last tick).

**There is no separate IDLE state.** `START` plays both roles: while the line is idle `sample` stays at 0, and the first low tick starts the count. The FSM and the output logic are gated by `clk_en`, so every state change and every capture happens on a tick, exactly once.

![Rx frame timing](docs/uart_rx_frame_timing.png)

#### The `ready` / `rdy_clr` handshake

`ready` means "there is a new byte that nobody has read yet". It is a level that stays high until the consumer acknowledges.

| Event | Effect on `ready` |
|---|---|
| Middle of the stop bit (`sample = 6`) | Set to 1, **once** per byte |
| `rdy_clr = 1` | Cleared |
| `rdy_clr = 1` on the same clock as the set | The set wins (the new byte is not lost) |
| First data bit of the next frame is captured | Cleared (`data_parallel` is being overwritten) |
| Reset | Cleared |

Setting `ready` on only one tick of the stop bit matters: if it were set on every tick, it would override the acknowledge and `ready` would come back right after being cleared.

When frames arrive back-to-back, `data_parallel` stays valid for about two bit times (33 ticks) after `ready` rises. With an idle line it stays valid until the next frame starts. The consumer must read it in that window.

#### Reset values

`ready = 0`, `data_parallel = 0`, `state = START`, `sample = 0`, `counter = 0`.

#### Why sample in the middle of the bit?

The edges of a bit are where the line is changing and where timing errors show up: the start detection is up to one tick late, and the transmitter and receiver clocks never match exactly. Tick 7 of 16 is the farthest point from both edges. Because `sample` runs freely from the start bit and wraps every 16 ticks, it stays aligned with every following bit without any resynchronisation.

---

## 4. Verification approach 1: directed Verilog testbenches

One testbench per block, plus one for the whole UART. They are plain Verilog, work in any simulator, and print `PASS` / `FAIL` lines.

| Testbench | Module under test | Top module | What it checks |
|---|---|---|---|
| `baud_generator_tb.v` | `baud_generator` | `baud_generator_tb` | Both enables are 0 during reset and never X. Each pulse is exactly one clock wide. Spacing is exactly 326 clocks (`rx_en`) and 5209 clocks (`tx_en`). The pulse counts over the run match the expected totals. Sampling is on the falling edge to avoid races. |
| `tx_tb.v` | `tx` | `tx_tb` | Idle state (line high, `busy` low) after reset and before any write. Sends `A5`, `3C`, `00`, `FF`. Reads the serial line like a receiver would: finds the start bit, samples the middle of each bit. Checks start = 0, the 8 data bits (LSB first), stop = 1, `busy` high during the whole frame and low afterwards. `clk_en` is a pulse every 16 clocks (a stand-in for `tx_en`). |
| `rx_tb.v` | `rx` | `tb_rx` | Corner-case testbench, described below. |
| `uart_tb.v` | `UART` | `uart_tb` | System test through the internal loopback at the real 50 MHz / 9600 timing. Idle state after reset. For `A5`, `3C`, `00`, `FF`: write, `busy` rises, `ready` rises, `data_out` equals the byte sent, `rdy_clr` clears `ready`, `busy` drops. Every wait has a timeout so a hung design fails instead of hanging the simulation. |

### The receiver testbench (`rx_tb.v`)

The receiver has the most subtle behaviour (oversampling, glitches, handshake), so it gets the deepest testbench. It is **black-box**: it only touches the ports, and it is self-checking.

**Structure**

| Part | Role |
|---|---|
| Tick generator | Drives `clk_en`: fixed divider (1, 2, 3, 5, 8, 13 clocks per tick) or random spacing, including ticks on consecutive clocks |
| Transmitter model | Builds frames (start, 8 data bits LSB first, stop) aligned to the ticks. Start length, bit length and stop length are all adjustable. |
| Consumer model | Acknowledges with `rdy_clr` after a chosen delay and width, never, or tied high |
| Scoreboard | Every byte sent is queued. Every rise of `ready` must match the next queued byte. A rise with nothing pending is an error. |
| Checks | No X on outputs after reset, `ready` low before the stop bit, `ready` high at the end of the stop bit when nobody acknowledges |

**Tests**

| Test | What it covers |
|---|---|
| T01 | Power-up reset, 300 idle ticks: nothing may happen |
| T02 | Directed patterns `00 FF A5 5A 01 80 55 AA 0F F0 7F FE` |
| T03 | Walking ones and walking zeros: checks bit order and every bit position |
| T04 | All 256 byte values, back-to-back with no idle time between frames |
| T05 | Random data with random idle gaps (0 to 40 ticks) |
| T06 | Different `clk_en` rates: tied high, dividers 1 to 13, and irregular spacing |
| T07 | Handshake: earliest ack, random ack delays, no ack (flag must hold), 1-clock ack clears and stays low, ack in the middle of the stop bit must stick, `rdy_clr` tied high, ack landing on the exact tick the byte completes |
| T08 | Start-bit glitches of 1 to 14 low ticks are rejected, the receiver recovers, repeated chatter, glitch right before a real frame |
| T09 | Sampling phase: start bit longer by 0 to 6 ticks still decodes |
| T10 | Resets: with an unread byte waiting, mid data bit, mid stop bit, mid start bit, 1-clock reset |

**Design limits it reports (INFO lines, not errors)**

| Probe | Result |
|---|---|
| Low glitch of exactly 15 ticks on an idle line | Accepted as a start bit, delivers a bogus `FF` |
| Stop bit = 0 (framing error) | No byte delivered (stop-bit check) |
| Line held low for 30 bit times (a break) | No byte delivered |
| Short stop bit (8 ticks) followed by the next frame | Both frames decode |
| Start-bit skew of +7 ticks / +8 ticks | Decodes / does not decode (margin is about 7 ticks) |
| Bit time of 15 or 17 ticks (6.25 % mismatch) | Outside the margin. The result depends on the data byte, so a pass here is luck. |

**Results.** 604 frames sent, 604 bytes verified, 0 errors. The result is identical in Icarus Verilog 12.0 and QuestaSim 2021.1.

**Does the testbench catch bugs?** It was run against nine deliberately broken copies of `rx`: `ready` set on every stop-bit tick, `ready` set during DATA, FSM not gated by `clk_en`, bit counter counting every tick, no start-bit filter, `rdy_clr` ignored, MSB-first, sampling at the bit edge, and `ready` not reset. All nine failed, so the checks are not vacuous.

---

## 5. Verification approach 2: layered SystemVerilog testbench

![SV testbench architecture](docs/sv_testbench_architecture_with_test_layer.png)

The DUT is the full `UART` top, and the testbench is a set of classes that each do one job and talk through mailboxes. Stimulus is randomized and the expected result comes from a reference model.

### 5.1 The interface: `uart_if.sv`

`clk` is an input port of the interface. Everything else is a `logic` signal shared by the driver, the monitor and the DUT.

| Signal | Width | Driven by | Meaning |
|---|---|---|---|
| `clk` | 1 | testbench top (port) | Clock |
| `rst` | 1 | driver | Reset, active low |
| `wr_en` | 1 | driver | Write request |
| `data_in` | 8 | driver | Byte to send |
| `rdy_clr` | 1 | driver | Acknowledge |
| `busy` | 1 | DUT | Transmitter busy |
| `ready` | 1 | DUT | Receiver has a byte |
| `data_out` | 8 | DUT | Received byte |

The classes use a `virtual uart_if vif` handle to reach these signals.

### 5.2 The components

| File | Class | Role |
|---|---|---|
| `transaction.sv` | `transaction` | One random stimulus item: `data_in`, `wr_en`. Has a `display()` helper. |
| `generator.sv` | `generator` | Creates `count` randomized transactions and puts them in the `gen2drv` mailbox. |
| `driver.sv` | `driver` | Takes transactions from `gen2drv` and turns them into pin activity on `vif`. Also has the `reset` task. |
| `monitor.sv` | `monitor` | Watches the pins only (never drives). Sends what went in to the reference model and what came out to the scoreboard. |
| `ref_model.sv` | `ref_model` | Computes the expected output for each input. |
| `scoreboard.sv` | `scoreboard` | Compares actual and expected, counts passes and failures, prints a report. |
| `environment.sv` | `environment` | Builds the mailboxes and all five components, runs reset (`pre_test`), forks all `run()` tasks (`test`), waits for `N` transactions, and prints the scoreboard report (`post_test`). |
| `test.sv` | `test` | Wraps `environment`, passes `vif` and transaction count `N`, and calls `env.run()`. |
| `uart_pkg.sv` | `uart_pkg` | Package that `` `include ``s all class files in dependency order. |
| `top.sv` | `top` (module) | Generates the 50 MHz clock, instantiates `uart_if` and the `UART` DUT, runs `test` with `N = 100`, and includes a simulation timeout. |

**Randomization (`transaction.sv`).** The weights push the test towards the interesting cases.

| Field | Constraint |
|---|---|
| `wr_en` | 80 % `1`, 20 % `0` (a `0` is an idle cycle: no write) |
| `data_in` | 10 % `FF`, 10 % `00`, 80 % spread over `01` to `FE` |

**Driver (`driver.sv`).**

`reset`: drive `rst = 0`, `data_in = 1`, `wr_en = 0`, `rdy_clr = 0` for 10 clocks, release `rst`, wait 10 more clocks.

`drive(tr)` for a write (`wr_en = 1`) follows the same handshake a real consumer would:

1. At a clock edge, put `data_in` and `wr_en` on the pins.
2. `wait(busy)`: the transmitter accepted the byte.
3. Next clock edge: lower `wr_en`.
4. `wait(ready)`: the receiver has the byte.
5. Next clock edge: raise `rdy_clr`.
6. `wait(!ready)`: the acknowledge worked. Next clock edge: lower `rdy_clr`.
7. `wait(!busy)`: the frame is completely finished.

For `wr_en = 0` the driver just puts the idle values on the pins. The driver therefore sends one byte at a time and also exercises the `ready` / `rdy_clr` handshake on every transaction.

**Monitor (`monitor.sv`).** Two parallel loops:

| Loop | Triggers on | Samples | Sends to |
|---|---|---|---|
| Input side | `posedge busy` (a byte was accepted) | `data_in` | `mon2rm` mailbox |
| Output side | `posedge ready` (a byte arrived) | `data_out` | `mon2sb` mailbox |

**Reference model (`ref_model.sv`).** For a loopback UART the correct output is the byte that was sent, so the model passes each input byte straight to the scoreboard. It is deliberately simple; it is the place to add behaviour later (for example a model that also predicts timing).

**Scoreboard (`scoreboard.sv`).** Takes one actual byte from `mon2sb` and one expected byte from `rm2sb`, in order, and compares with `===` (so X or Z fail). Prints `[SB] PASS` or `[SB] FAILED`, and `report()` prints the totals.

### 5.3 How the pieces connect

All connections are made in the constructors, and `environment.sv` creates the mailboxes and passes them in.

| Mailbox | Type | From | To |
|---|---|---|---|
| `gen2drv` | `mailbox #(transaction)` | generator | driver |
| `mon2rm` | `mailbox #(logic [7:0])` | monitor | ref model |
| `mon2sb` | `mailbox #(logic [7:0])` | monitor | scoreboard |
| `rm2sb` | `mailbox #(logic [7:0])` | ref model | scoreboard |

| Constructor | Arguments |
|---|---|
| `generator` | `new(gen2drv, count)` |
| `driver` | `new(gen2drv, vif)` |
| `monitor` | `new(vif, mon2rm, mon2sb)` |
| `ref_model` | `new(mon2rm, rm2sb)` |
| `scoreboard` | `new(mon2sb, rm2sb)` |
| `environment` | `new(vif, N)` |
| `test` | `new(vif, N)` |

**Data flow for one byte**

1. `generator` randomizes a `transaction` and puts it in `gen2drv`.
2. `driver` takes it out and drives the pins of `uart_if` (see the handshake above).
3. The DUT transmits the byte, receives it through the loopback and raises `ready`.
4. `monitor`, at `posedge busy`, takes `data_in` and puts it in `mon2rm`. `ref_model` forwards it through `rm2sb`. This is the **expected** byte.
5. `monitor`, at `posedge ready`, takes `data_out` and puts it in `mon2sb`. This is the **actual** byte.
6. `scoreboard` takes one byte from each of `mon2sb` and `rm2sb`, compares them, and prints `PASS` or `FAILED`.

### 5.4 Running the layered testbench

`environment.sv`, `test.sv`, `uart_pkg.sv`, and `top.sv` are implemented in `tb/`.

Compile order: interface (`uart_if.sv`), package (`uart_pkg.sv`, which includes the classes in dependency order), RTL (`design/*.v`), and `top.sv`.

```bash
vlib work
vlog design/baud_generator.v design/tx.v design/rx.v design/uart.v \
     tb/uart_if.sv tb/uart_pkg.sv tb/top.sv
vsim -c -do "run -all; quit" work.top | tee logs/class_tb.log
```

---

## 6. Comparing the two approaches

| | Approach 1: directed Verilog | Approach 2: layered SystemVerilog |
|---|---|---|
| Granularity | Each block alone, plus the whole UART | Whole UART only |
| Stimulus | Hand-written, includes exact corner cases (glitches, resets, skew, back-to-back frames) | Randomized with weighted constraints |
| Checking | Compares against the standard UART frame format, independently of the design | Compares received byte with sent byte |
| Sees the serial line | **Yes** (`tx_tb` reads it, `rx_tb` drives it) | **No** (it is internal to the loopback) |
| Catches a matching tx/rx bug (for example both MSB-first) | **Yes**: `tx_tb` and `rx_tb` check the true frame format | **No**: the two bugs cancel in the loopback |
| Catches timing and handshake corner cases | Yes, directed | Only the normal handshake |
| Reuse and scaling | Simple, quick to read, tied to each test | Components are reusable, easy to add coverage, constraints and checks |
| Simulator needs | Any Verilog simulator | Needs SystemVerilog support (classes, mailboxes, virtual interfaces) |

They are complementary. The directed testbenches prove each block is correct against the UART standard. The layered testbench proves the blocks work together over many random bytes without having to write each one by hand.

---

## 7. How to run

Top module names: `baud_generator_tb`, `tx_tb`, `tb_rx` (in `rx_tb.v`), `uart_tb`, and `top` (in `top.sv` for the SystemVerilog testbench).

**QuestaSim**

```bash
vlib work
vlog design/rx.v tb/rx_tb.v
mkdir -p logs
vsim -c -do "run -all; quit -f" tb_rx | tee logs/results.log
```

For the other directed testbenches, compile the matching RTL file(s) from `design/` with the testbench and use that top-level name (`uart_tb` needs all four RTL files). For the layered SystemVerilog testbench, see [Section 5.4](#54-running-the-layered-testbench).

**Icarus Verilog** (free)

```bash
iverilog -g2012 -o sim tb/rx_tb.v design/rx.v && vvp sim
```

Add `-DDUMP` to `iverilog` to write `tb_rx.vcd` for a waveform viewer.

**Vivado xsim**

```bash
xvlog design/rx.v tb/rx_tb.v
xelab tb_rx -s sim
xsim sim -runall
```

A passing run of `rx_tb.v` ends with `RESULT: PASS`. The other directed testbenches end with `PASS: all checks passed` (or the equivalent `PASS:` line for the baud generator).

**Results recorded so far**

| Testbench | Result | Log | Simulator |
|---|---|---|---|
| `baud_generator_tb.v` | PASS: `rx_en` every 326 cycles (63 pulses), `tx_en` every 5209 cycles (4 pulses) | `logs/sim_20261213_005326.log` | QuestaSim 2021.1 |
| `tx_tb.v` | PASS: all checks passed (`0xa5`, `0x3c`, `0x00`, `0xff`) | `logs/sim_20261215_202521.log` | QuestaSim 2021.1 |
| `rx_tb.v` (`tb_rx`) | PASS: 604 frames, 604 bytes verified, 0 errors | `logs/results.log` | Icarus 12.0, QuestaSim 2021.1 |
| `uart_tb.v` | PASS: all checks passed (`0xa5`, `0x3c`, `0x00`, `0xff`) | `logs/results_uart.log` | QuestaSim 2021.1 |
| `top.sv` (SV layered TB, `N=100`) | PASS: 76 writes checked, 0 failed | `logs/class_tb.log` | QuestaSim 2021.1 |

---

## 8. Known limits and next steps

**Receiver design limits** (reported by the INFO probes in `rx_tb.v`)

- A low glitch of exactly 15 ticks is accepted as a start bit, because the `START` to `DATA` transition does not look at the line again. A `~data_serial` check on that transition would close it.
- Tolerance to a baud-rate mismatch between transmitter and receiver is limited by 16x oversampling. As a rule, keep the total mismatch under about 4 %.
- `data_parallel` is overwritten by the next frame, so the consumer must read it soon after `ready` rises.

**Directed testbenches**

- `baud_generator_tb.v`, `tx_tb.v` and `uart_tb.v` check a few fixed bytes. They could be extended with the random-byte loop and the scoreboard approach used in `rx_tb.v`.

**SystemVerilog testbench**

- `environment.sv` waits for `drv.count == N_trans` followed by 10 clocks; waiting on the scoreboard count (one result per write) would be more robust if pipelined/back-to-back writes are added.
- The driver sends one byte at a time, so back-to-back frames are not stressed. A second driver mode that sends the next byte as soon as `busy` drops would cover this.
- The loopback hides the serial line. To check the frame format in this environment too, bind a monitor to the internal `tx` to `rx` wire.
- Add functional coverage: data values (`00`, `FF`, walking bits, all bit transitions), `wr_en` while `busy`, and reset in the middle of a frame.
- The reference model is a pass-through. It is correct for the data path, but it does not check timing.
