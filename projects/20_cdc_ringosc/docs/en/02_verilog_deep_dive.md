<!-- source: ../02_verilog_deep_dive.md sha256:a1d5d03a55865c35 -->
# 20_cdc_ringosc — Verilog deep dive

*Deutsche Fassung: [../02_verilog_deep_dive.md](../02_verilog_deep_dive.md)*

## 1. Modules

| File | Content |
| :--- | :--- |
| `rtl/ro_ring.v` | Ring for synthesis: `LUT2` (INIT `4'h7`, NAND of `en` and feedback) + 14 × `LUT1` (INIT `2'b01`), all with `DONT_TOUCH`. Nets `n[14:0]` with `ALLOW_COMBINATORIAL_LOOPS`. Output via `BUFG`. `en = 0` → ring stops, `ro = 1`. |
| `rtl/ro_ring_sim.v` | Behavioral model for Icarus, same module `ro_ring`: half period `STAGES · 0.4813 ns` (deliberately no rational ratio to 10 ns), normally distributed jitter 50 ps. `sim.sh` uses this file, `build.sh` the real one. |
| `rtl/cdc_ringosc_core.v` | Ring domain: `ro_div` (24 bit, no reset, init 0), `async_q <= ro_div[div_k]`. clk domain: frequency counter, synchronizers A/B, measurement window, RNG, status word. |
| `rtl/axi_cdc_ringosc.v` | AXI4-Lite slave, register bank, W1P pulses, `USR_ACCESSE2`, instances of core, `evt_detect` and `common/rtl/evt_log.v` |
| `rtl/evt_detect.v` | writes `{event_seq, status_word}` into the event FIFO on every change of the status word |
| `rtl/heater.v` | from 0x2003: 4 heater groups of `HEAT_FF` flip-flops each (synthesis 4096, simulation 16) that toggle in every clock when enabled |

From 0x2003 the core instantiates `ro_ring` a second time as REF (`u_ring_ref`) with a 4-bit divider. The divider REF ÷ 1024 for J13 hangs as a ripple stage `ref_hi` on `ref_div[3]`, so that the ring net gets no extra load and DUT and REF stay symmetric.

### 1.1 Why `async_q` and not `ro_div[div_k]` directly

The multiplexer over the 24 divider bits is combinational logic. Switching `div_k` (from the clk domain) could create glitches at the mux output that the synchronizer sees as an edge. `async_q` is an FF in the ring clock, i.e. a clean output. `div_k` is quasi-static: after switching, `async_q` is undefined for a few ring clocks, then stable. This crossing is documented as a waiver in `constraints_impl.xdc`.

### 1.2 Synchronizers A and B

```verilog
(* ASYNC_REG = "TRUE" *) reg sa1, sa2;
(* ASYNC_REG = "TRUE" *) reg sb1, sb2;
always @(posedge clk) begin
    sa1 <= async_q;  sa2 <= sa1;
    sb1 <= async_b;  sb2 <= sb1;   // async_b = async_q (simulation: + SIM_SKEW_PS)
end
assign sync_lvl = one_ff ? sa1 : sa2;   // counting path: 1 or 2 stages
wire dis = sa2 ^ sb2;                    // disagreement, compared after 2 stages each
```

The comparison happens after the second stage so that any metastability of the first stage does not run into the comparator. The disagreement itself already arises at the first sampling.

In simulation, `SIM_SKEW_PS` delays path B (`assign #(…)`). This gives the testbench a known target value for Δt. In synthesis the parameter is 0, and the branch with the delay does not exist.

### 1.3 Frequency counter, measurement window, RNG

- **Frequency:** `f_sync` (2 FF) on `ro_div[3]`, rising edges per gate time (`GATE_CYC` = 10⁸, simulation 2000). `freq_valid` is set after the first gate time and stays set, even with the ring off. The backend therefore discards the next, partial result after every value of 0 (ring was off).
- **Measurement window:** `win_start` (W1P) clears `CDC_CNT`/`DIS_CNT` and runs for `win_ms` milliseconds (`MS_CYC` = 10⁵, simulation 100). Then `win_busy = 0`, `win_done = 1`. `win_ms = 0` acts like 1.
- **RNG:** `r_sync` (2 FF) on `ro_div[0]`, one raw bit every 2<sup>`rng_exp`</sup> clocks, pairs 01 → 0, 10 → 1, 00/11 discarded. `RNG_DATA` shifts in from the right, `RNG_CNT` counts output bits, `RNG_RAW` raw bits.

## 2. Register map (AXI `0x43C00000`)

| Addr. | Name | R/W | Bits |
| :-: | :--- | :-: | :--- |
| `0x00` | CTRL | R/W | `[0]` ro_en, `[1]` one_ff, `[6:2]` div_k (limited to 23), `[7]` W1P clear, `[8]` W1P start window, `[9]` rng_en, `[13:10]` rng_exp, `[14]` W1P soft_reset, `[15]` log_lvl |
| `0x04` | WIN | R/W | `[15:0]` window length in ms (byte-writable) |
| `0x08` | STATUS | R | `[31:16]` event_seq, `[15:0]` status word: `[0]` ro_en, `[1]` level (only with log_lvl), `[2]` win_busy, `[3]` one_ff, `[4]` freq_valid, `[5]` dis_tgl (toggles per disagreement), `[6]` rng_en, `[7]` win_done |
| `0x0C` | RO_FREQ | R | edges of ro/16 in the last gate time (× 16 = Hz) |
| `0x10` | CDC_CNT | R | edges behind the synchronizer in the window |
| `0x14` | DIS_CNT | R | clocks with A ≠ B in the window |
| `0x18` | VERSION | R | `0xNNMMPPPP` from `VERSION` |
| `0x1C` | BUILD_TS | R | `USR_ACCESSE2` |
| `0x20`–`0x30` | Event log | | as in projects 17/18 (`EVT_STATUS`, head timestamp, head data, `EVT_CTRL`, `TIME_NOW`) |
| `0x34` | RNG_DATA | R | last 32 output bits |
| `0x38` | RNG_CNT | R | number of output bits |
| `0x3C` | RNG_RAW | R | number of raw bits |
| `0x40` | CTRL2 | R/W | from 0x2003: `[0]` dut_dc, `[1]` ref_burst, `[2]` ref_cont, `[7:4]` meas_exp, `[11:8]` heat_en (per group), from 0x2004 `[15:12]` heat_per (0 = continuous, n = period 2<sup>n+20</sup> clocks) |
| `0x44` | REF_CNT | R | REF edges / 16 of the last gate time |
| `0x48` | S_DUT | R | DUT in the last measurement gate |
| `0x4C` | S_REF | R | REF in the same measurement gate |
| `0x50` | S_SEQ | R | number of measurement gates |
| `0x54` | GATE_CNT | R | number of gate times |
| `0x58` | HEAT_INFO | R | `[15:0]` FF per group, `[19:16]` number of groups, `[29]` heater phase, `[30]` measurement gate running, `[31]` heater tap |

Status word from 0x2003 additionally: `[8]` dut_dc, `[9]` ref_burst, `[10]` ref_cont, `[11]` heat_on. The measurement gate is deliberately not in the status word (one event per second), and `heat_on` shows the enable, not the phase; otherwise the event log would overflow with short heating periods.

Reset: ring off, k = 10, rng_exp = 4, WIN = 1000 ms. `clear` clears counters, window and RNG, but not the frequency counter. `soft_reset` resets the core and the event log.

## 3. Constraints and build check

| File | Content |
| :--- | :--- |
| `vivado/constraints.xdc` | `USR_ACCESS TIMESTAMP`; `ALLOW_COMBINATORIAL_LOOPS` on `*/u_ring/n*`; `LUTLP-1` as warning; `create_clock ro_clk 5 ns` at `u_ring/u_bufg/O` |
| `vivado/constraints_impl.xdc` | implementation only (`USED_IN_SYNTHESIS false`): `set_clock_groups -asynchronous` between `clk_fpga_0` and the ring clocks, `create_waiver` for the intended CDC-1 crossings; from 0x2003 Pblocks `pb_ring_dut` (`SLICE_X80Y130:X81Y133`) and `pb_ring_ref` (`X80Y136:X81Y139`) with `EXCLUDE_PLACEMENT` and the same relative `LOC` placement per stage, plus `pb_heat_g0` … `g3` at four heights |
| `vivado/pmod_j13_la.xdc` | from 0x2003: `la[7:0]` on J13, LVCMOS33, SLEW FAST, DRIVE 8, `set_false_path` to the ports |

`clk_fpga_0` comes from the PS7 IP and does not yet exist in the top-level synthesis. That is why the clock groups live in a separate, implementation-only file. After routing, `build.tcl` checks:

```text
CHECK: WNS=1.644 ns WHS=0.025 ns Latches=0 FDCE/FDPE=0 Ring-LUTs=15 Ring-BUFG=1 REF-LUTs=15 REF-BUFG=1 LOC=30 Heiz-FF=16384 SRL=0
CHECK-HEAT: G0=4096FF@Y109-134 G1=4096FF@Y79-104 G2=4096FF@Y45-70 G3=4096FF@Y0-18
```

It aborts if timing is violated, latches or asynchronous resets appear, a ring is incomplete (if Vivado optimized it away, the build delivers no dead bitstream), not all 30 ring LUTs are placed fixed, or heater FFs are missing. `CHECK-HEAT` reports the actual location of each heater group, because a Pblock that is too small becomes soft instead of aborting the build. The clock for J13 goes through an `ODDR` (under `ifdef SYNTHESIS`; the simulation uses an `assign`). In addition there are `clocks.rpt`, `cdc_report.rpt` (2 endpoints waived) and `drc.rpt` (2 × LUTLP as warning).

## 4. Testbenches

### `tb/tb_cdc_ringosc.v` (33 checks)

Two cores in parallel: `dut` with `SIM_SKEW_PS = 50`, `dut0` without skew as counter-check. Reference counters count the edges directly at the ring and at `async_q`.

| Group | Checks |
| :--- | :--- |
| A | ring off → frequency 0; ring model in range; `freq_cnt` = ring edges / 16 (± 2); status bits |
| B | k = 3: `CDC_CNT` = reference (± 2), window end, counters frozen, 1-FF mode, `win_ms = 0` |
| C | k = 0, 300 ms: Δt estimate hits 50 ps (30 … 75, measured 48–54 over four seeds); counter-check without skew: 0 disagreements |
| D | RNG: raw bit every 16 clocks, yield < 50 %, word not constant, `rng_en = 0` stops |
| E | `clear`, `log_lvl` on/off, ring off again |
| F | from 0x2003: REF without enable stands still, REF counts (simulation 5 % slower), measurement gate at `meas_exp` 0 and 2, full gate time in the measurement gate, rings stand still outside, status bits `dut_dc`, `ref_burst`, `heat_on` |

Lesson from development: with exactly 14.4 ns period (rational to 10 ns) the Δt estimate was 38 instead of 50 ps, because the phase hits only a few points within the clock. Hence `0.4813 ns` per stage in the model. The same can happen on the board, so compare measurements over several k.

### `tb/tb_axi_cdc_ringosc.v` (89 checks)

VERSION, BUILD_TS, reset values, CTRL readback, k limit, W1P bits read 0, WIN byte-wise, RO_FREQ, window sequence via STATUS, CDC_CNT, DIS_CNT = 0 without skew, RNG counters, event log entries, `clear`, `soft_reset`. From 0x2003 group G: CTRL2, HEAT_INFO, heater groups toggle or stand still, REF_FREQ, S_SEQ, S_REF, GATE_CNT. From 0x2004 group H: `heat_per` readback, period and duty cycle, only enabled groups, J13-6 shows the phase, status word shows the enable, a new period starts with "on", `heat_per = 0` heats continuously. Every AXI transaction additionally checks the `OKAY` response.

## 5. Resources

State `0x20020001` (without REF and heater): 818 LUTs (140 as LUTRAM for the event FIFO, 15 in the ring), 998 registers (970 FDRE, 28 FDSE), 2 BUFG, no latches, no FDCE/FDPE.

State `0x20040000`: additionally the REF ring (15 LUTs, 1 BUFG), 16 384 heater FFs, one `ODDR`, WNS +1.644 ns, WHS +0.025 ns. Total utilization was not logged for this build.
