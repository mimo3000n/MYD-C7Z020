# FPGA learning projects on the MYD-C7Z020-V2

*Deutsch: Die Projekte 15–18 sind derzeit nur deutsch dokumentiert, 19 bis 21 in beiden Sprachen. Jede Datei hat oben einen Link zur anderen Sprache.*

A series of small, self-contained projects that build up digital logic from the gate to clock-domain crossing and arithmetic, each on the **MYIR MYD-C7Z020-V2** (Zynq-7020, `xc7z020clg400-1`). Every project has the same structure: Verilog RTL with testbenches (Icarus), a Vivado 2026.2 build with hard checks, an AXI4-Lite register map at `0x43C00000`, a Python backend on the board with a web dashboard (`http://192.168.50.2:8080`), a mock of the hardware for testing without the board, and documentation with screenshots and measurements.

## Projects

| No. | Project | What it shows | HW / SW | Documentation |
| :-: | :--- | :--- | :--- | :--- |
| 15 | [15_jk_flipflop](15_jk_flipflop/) | JK flip-flop with priority preset/clear, the forbidden state Q = /Q = 1, three clock sources | `0x15010001` | [DE](15_jk_flipflop/15_jk_flipflop_README.md) |
| 16 | [16_jk_counter_sync_async](16_jk_counter_sync_async/) | 4-bit counter twice: synchronous vs. ripple, with programmable gate delay; glitches at `0111 → 1000` | `0x16010001` | [DE](16_jk_counter_sync_async/README.md) |
| 17 | [17_sr_latch](17_sr_latch/) | SR latch (NOR, NAND, gated, D latch), races, debouncing, first hardware event log | `0x17020001` / 1.1.7 | [DE](17_sr_latch/17_sr_latch_README.md) |
| 18 | [18_d_flipflop](18_d_flipflop/) | D latch → master-slave → D flip-flop, setup/hold model, stimulus sweep | `0x18050000` / 0.7.2 | [DE](18_d_flipflop/README.md) |
| 19 | [19_ttl_7474](19_ttl_7474/) | 74x74 as a 6-NAND gate model next to a behavioral model: delay, setup/hold and metastability emerge from the structure; τ measured with gate jitter; configurable gate delay, transport vs. inertial, per-gate rise/fall delays, unrest profile | `0x19040000` / 0.4.2 | [EN](19_ttl_7474/README.en.md) · [DE](19_ttl_7474/README.md) |
| 20 | [20_cdc_ringosc](20_cdc_ringosc/) | ring oscillator as a truly asynchronous source: aliasing, sampling window of two synchronizers (≈ 92 ps), jitter RNG; heater experiment with lock-in on local supply drop | `0x20040000` / 0.5.2 | [EN](20_cdc_ringosc/README.en.md) · [DE](20_cdc_ringosc/README.md) |
| 21 | [21_alu8_slice](21_alu8_slice/) | 8-bit ALU from two 4-bit slices in the style of 74181/74182/Am2901: one adder for 12 of 16 opcodes, C vs. V as two readings of the same bits; built-in self-test over all 2 M vectors with MISR signature and predicted stuck-at error counts; first full test of the ALU from 04 | `0x21010000` / 0.1.0 | [EN](21_alu8_slice/README.en.md) · [DE](21_alu8_slice/README.md) |
| 22 | [22_mux](22_mux/) | multiplexer in five coding styles: mux2 plus four 4:1 variants (nested ?:, case, index, AND-OR) - one LUT6 each in silicon, different X behaviour in simulation; exhaustive testbench with deliberate-bug and latch checks, live block diagram, 1.4e9 board steps without mismatch | `0x22010000` / 0.1.0 | [DE](22_mux/README.md) |
| 99 | [99_bbtpl](99_bbtpl/) | slim template for the building-block projects 22-29: AXI4-Lite skeleton, auto counter with mask-based bit distribution (like PDEP), event log, J13 logic-analyzer port with trigger, dashboard generated from IO_SPEC, generic simulation with deliberate-bug and latch checks, cell and flip-flop count per instance, SNAP register for consistent x/y readout | `0x99010001` / 0.1.0 | [DE](99_bbtpl/README.md) |
| – | [common](common/) | shared parts: event log FIFO (`evt_log.v`), register access and event poller (`fpga_common.py`), web base, version, screenshot, sync and push scripts | – | [workflow (DE)](common/docs/projekt_workflow.md) |

## Suggested reading order

The projects build on each other, but each can be read on its own:

1. **15 → 16:** a flip-flop as a building block, then many of them — and why a ripple counter shows states that never "exist".
2. **17 → 18:** where storage comes from: a feedback loop of two gates (latch), two latches make an edge-triggered flip-flop.
3. **19:** the real 74x74 structure of six NAND gates. Setup, hold and propagation delay are no longer parameters but consequences; a race leads to metastability, and with noise its decay time τ becomes measurable.
4. **20:** leaving the single clock: a ring oscillator as an independent clock source shows what synchronizers do in practice, and that the supply voltage on the die is not the same everywhere.
5. **21:** from storage to computation: an ALU built from slices as in 1970s CPUs, with a self-test that has to agree with four independent models. Next stages: gate model with visible carry ripple, carry-lookahead, and a small CPU.

## Common workflow

Sources are edited in a WSL working copy; this repository is the published state. Each project has `scripts/sim.sh`, `scripts/test_sw.sh`, `scripts/build.sh`, `scripts/deploy.sh`; publishing goes through `common/scripts/push_project.sh` (tests, sync, preview, password check, commit). `common/scripts/check_translations.sh` keeps the English files in step with their German sources.
