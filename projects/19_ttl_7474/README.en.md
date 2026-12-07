<!-- source: README.md sha256:bead0b2544f8a827 -->
# 19_ttl_7474 — 74x74 as a 6-NAND gate model vs. a behavioral model (MYD-C7Z020-V2)

*Deutsche Fassung: [README.md](README.md)*

Interactive FPGA project on the **MYIR MYD-C7Z020-V2** (`xc7z020clg400-1`, 100 MHz `FCLK_CLK0`, AXI4-Lite at `0x43C00000`): both halves of a 74x74 are modeled twice, as a **6-NAND gate model** (1 gate step = 10 ns) and as a **behavioral model** with a setup/hold window, side by side on the same inputs. In the gate model, setup, hold, propagation delay, races and metastability emerge from the structure itself; with switchable gate jitter, the resolution time of metastability becomes measurable. Hardware event log from `common/rtl/evt_log.v`, web dashboard at `http://192.168.50.2:8080`.

![Dashboard: metastability statistics](docs/images/06_19_ttl_7474.png)

## Verified figures (`HW 0x19040000` / `SW v0.4.0`, Vivado 2026.2)

Build `2026-12-07 15:11:57` (`USR_ACCESSE2` = `0x3E34F2F9`).

| Metric | Value | Details |
| :--- | :---: | :--- |
| **Clock (`clk_fpga_0`)** | `100.000 MHz` (`10.000 ns`) | 1 gate step = 1 clock |
| **Timing (setup)** | `WNS = +1.387 ns`, `TNS = 0.000 ns` | `0 / 4634` failing endpoints; delay configuration registered, see [02](docs/en/02_verilog_deep_dive.md#timing) |
| **Timing (hold)** | `WHS = +0.034 ns`, `THS = 0.000 ns` | `0 / 4634` failing endpoints |
| **Pulse width** | `WPWS = +3.750 ns`, `TPWS = 0.000 ns` | `0 / 1743` failing endpoints |
| **Slice LUTs** | `1853 / 53200` (`3.48 %`) | `1705` logic, `148` LUT as memory (event FIFO, `88` RAMD64E) |
| **Slice registers** | `1590 / 106400` (`1.49 %`) | `1338` FDRE, `252` FDSE, **`0` FDCE/FDPE** |
| **Latches** | none | `build.tcl` aborts on any latch or FDCE/FDPE |
| **Simulation** | `81/81` (`tb_ttl7474_nand`), `49/49` (`tb_ttl_7474`), `38/38` (`tb_axi_ttl_7474`) | `test_sw.sh`: 59 checks, plus `hw_smoke.py` against the cycle-accurate mock |
| **Board** | `hw_smoke.sh`: `ALL_OK` | gate-model setup/hold table identical to simulation (sweep D→1: `NNNNXAAA`, at delay 4 `N×13 X×7 A×9` or `N×16 X A×12`, per gate G4 1/4 `N×5 X A×11`, G3 1/4 without race window; unrest profile of a clean D → 1 bit-exact `TG 0x02108021 T 0x000C000A LO 2`), 10 live screenshots with the same checks as the mock |

Compared with project 18 (`0x18050000`): +230 LUTs, +137 registers for 2 × 6 gate registers, 2 behavioral models, xorshift64 jitter, settle counters and the comparison. The configurable delay (`0x1902`) adds +427 LUTs and +230 registers: a 14-bit shift register and a 4-bit counter per gate. Delay per gate and edge (`0x1903`): +375 LUTs, +271 registers (`nr`, `nf`, `mask` per gate, 48-bit compare `cfg_q`). Unrest profile (`0x1904`): +62 LUTs, +71 registers (incl. 6 × 5-bit change counters, 2 × 9-bit timestamps, 16-bit counter G2 = 0, 6 bits `g1_q`); WNS drops from +1.676 to +1.387 ns.

## What the project shows

| Effect | Gate model (measured) |
| :--- | :--- |
| Propagation CP→Q | t_PLH = 2, t_PHL = 3 gate steps (same asymmetry as in the SN74LS74 datasheet) |
| Setup / hold | setup 1 step for D = 1, 2 steps for D = 0; hold 0 |
| Race | D changing in the critical step, or PRE_n/CLR_n released together: without noise the output latch oscillates forever |
| Metastability | with jitter an exponential decay, τ = 2.1 … 8.6 steps depending on noise level, minimum at p = 1/4 |
| MTBF principle | at p = 1/16, 2 of 3000 races still unresolved after 64 steps, expected n · e^(−64/τ) ≈ 1.1 … 1.8 |
| Transport vs. inertial | delay 1 … 15 steps: at n = 4, 7 offsets oscillate with transport, only one with inertial delay; τ grows like n^1.5 with transport and like √n with inertial delay (n = 8: 6.6 vs. 0.7 gate delays) |
| Per-gate delay | ↑/↓ per gate 1 … 4 steps: G5/G6 change nothing, G1 ↑4 tilts P(Q = 1) from 0.68 to 0.52, G4 ↓4 moves the race window to −3, G3 ↓4 makes it disappear |
| Unrest profile | changes per gate and settling time per latch: the race runs in the input latch (G3/G4 ≈ 2.2 changes, G5/G6 ≈ 1), a slow G5 only delays the output (+1.8 → +4.6 clocks) |

Two findings outside the FPGA as well: D and CP in **one** AXI write are a race in themselves, and `struct.pack_into` on `/dev/mem` writes zeros first. The second one led to a fix in `common/py/fpga_common.DevMemRegFile` (32-bit `memoryview`).

## Documentation

- [01 — General description](docs/en/01_general_description.md) (6-NAND structure, measurements, metastability, transport vs. inertial delay, per-gate delay, unrest profile)
- [02 — Verilog deep dive & AXI4-Lite register map](docs/en/02_verilog_deep_dive.md)
- [03 — Web dashboard & REST API](docs/en/03_web_dashboard.md) (with screenshots)
- [04 — Build, deploy & test workflow](docs/en/04_workflow.md)
- [Illustration plates](docs/en/19_ttl_7474_illustrations.md) (imported via `scripts/import_images.sh`, not yet added)
- [Image list](docs/images/README.md) · [RTL schematics](docs/schematics/)

## Known limitations

- Delays: either common (1 … 15 steps) or per gate and edge (1 … 4 steps), always equal for FF1 and FF2. Real gates differ in speed; the results are qualitatively right, the numbers are in gate steps, not in ns of a real chip.
- Metastability here is logical (oscillation in a unit-delay model), not analog. The jitter comes from a deterministic xorshift64: runs are reproducible, mock and board produce the same sequences.
- All inputs come from AXI registers in the same 100 MHz clock domain; the 2-FF synchronizer at the input only equalizes latency. Truly asynchronous inputs arrive with phase 2.
- The stimulus generator acts on FF1 only.

## Outlook: phase 2

A real 74HC74 on a breadboard at PMOD J13: the FPGA drives D, CP, PRE_n and CLR_n of chip and model simultaneously, a DSLogic U3Pro16 captures both. This puts t_PLH/t_PHL, setup and hold of the real chip next to the values of the gate model.
