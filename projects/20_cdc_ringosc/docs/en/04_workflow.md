<!-- source: ../04_workflow.md sha256:82cb3cd155aa5e7d -->
# 20_cdc_ringosc — Workflow

*Deutsche Fassung: [../04_workflow.md](../04_workflow.md)*

`common/docs/projekt_workflow.md` (German) applies. Deviations and additions:

## 1. Origin

Created with `common/scripts/new_project.sh 20 cdc_ringosc` from `18_d_flipflop` (first user of the generator, HW 20.1.0 / SW 0.1.0). Then rebuilt in stages, each with its own version step:

| Stage | Content | Version |
| :-: | :--- | :--- |
| 1 | RTL and testbenches (ring, core, AXI) | HW 20.2.0 (`hw major`, new register map) |
| 2 | XDC, `build.tcl`, `build.sh` for the ring | – |
| 2b | `constraints_impl.xdc`, CDC waivers | HW 20.2.1 (`hw patch`, constraints only) |
| 3 | backend with mock, XADC, evaluation | SW 0.2.0, gate window fix SW 0.2.1 |
| 4 | dashboard, screenshot hook | SW 0.3.0, hook timing fix SW 0.3.1 |
| 5 | REF ring, measurement gate, DC stress, heater, LA outputs on J13 | HW 20.3.0 |
| 5b | heater groups as distance series, BTI bar in the dashboard | HW 20.3.1, SW 0.4.0 |
| 6 | periodic heating (`heat_per`) as lock-in reference | HW 20.4.0, SW 0.5.0 |
| 6b | `EventPoller.reset_time()` after `soft_reset` | SW 0.5.1 |

## 2. Simulation

`scripts/sim.sh` compiles `rtl/ro_ring_sim.v` (behavioral model) instead of `rtl/ro_ring.v`. Both define the module `ro_ring`; only one of the two files may be in the same run.

## 3. Build

- `scripts/build.sh` additionally copies `rtl/ro_ring.v` and `vivado/constraints_impl.xdc` and fetches `clocks.rpt`, `cdc_report.rpt` and `drc.rpt`.
- `vivado/build.tcl` includes `constraints_impl.xdc` with `USED_IN_SYNTHESIS false`.
- The `CHECK:` line expects 0 FDCE/FDPE (instead of 1 as in 18), 15 LUTs and 1 BUFG each for DUT and REF, 30 fixed ring LUTs (`LOC=30`), 16 384 heater FFs and `SRL=0`. `CHECK-HEAT` shows the actual location of the heater groups; after every build it must match the table in docs/en/01 section 6, otherwise the heater measurements are not comparable.
- `build.sh` additionally copies `vivado/pmod_j13_la.xdc`.
- Expected messages that are not findings: `BD 41-737`/`41-1276` (from the common PS7 preset), 2 × `LUTLP` as warning in `drc.rpt`, 2 waived endpoints in `cdc_report.rpt`.
- The ring frequency changes with every build (placement). After a new build, do not carry over the frequency in README and docs/01, but measure it again.

```bash
./scripts/build.sh 2>&1 | grep -E 'CHECK:|CHECK-HEAT:|ERROR:|12-4739|Build script completed'
grep -E 'CDC-1|Waived' build/cdc_report.rpt | head
```

Read the `CHECK` lines only in `/mnt/d/vivado_builds/20_cdc_ringosc/vivado.log`. `grep … | tail` over several log files returns the lines of the alphabetically last file, not the newest.

## 4. Board

- `pkill` is missing in the BusyBox of the root FS. On the board there is a replacement script `/usr/bin/pkill` based on `pgrep`. It excludes itself and the calling shell, so that `ssh host 'pkill -f pattern'` does not end its own session. The project scripts do not need it; `deploy.sh` stops old backends via `/proc/*/cmdline`. If `procps` is added to the root FS later, delete the replacement script first.
- XADC: the Linux driver `xadc` provides `/sys/bus/iio/devices/iio:device0` (`in_temp0_*`, `in_voltage0_vccint_*`). No own `XADC` is instantiated in the PL; it would collide with the driver.
- Quick test without the dashboard:

```bash
ssh root@192.168.50.2 'B=0x43C000; devmem ${B}18; devmem ${B}00 32 0x29; sleep 2.2; echo $(( $(devmem ${B}0C) * 16 )) Hz'
```

## 5. Screenshots

The live run takes about 3–4 minutes (RNG sweep 12 × 8 s). In the mock, image 04 creates a heating ramp via `/api/mock`. Live it only shows the current history, without checking the tempco value.

## 6. Measurements with the logic analyzer (DSLogic U3Pro16 on J13)

- **Connection:** J13 pins 9/10 = GND, 11/12 = 3.3 V, pin 1 at the triangle. This is not the Digilent standard; check the schematic before connecting.
- **DSView:** for latency measurements buffer mode, 3 channels, 1 GHz, 1 ms, threshold 1.6 V. For heater measurements stream mode 50 MHz over seconds to minutes. Export as CSV (compressed data) to `C:\Users\mimo3`, then copy to `~/FPGA/meas/20_cdc_ringosc`.
- **Evaluation** (all in `scripts/`, channels 0 1 2 by default):

| Script | Call | Purpose |
| :--- | :--- | :--- |
| `la_latency.py` | `file.csv [ch_async ch_sync ch_clk]` | synchronizer latency in pin clocks, phase of the asynchronous edge |
| `la_heatstep.py` | `file.csv [window_ms=10] [ch_dut ch_ref ch_heat]` | frequency in windows around a heater step |
| `la_heatgroups.py` | `file.csv [ch_dut ch_ref ch_heat]` | all phases of a group sequence, each against the second before |
| `la_lockin.py` | `file.csv [window_ms=1] [ch_dut ch_ref ch_heat]` | fold onto a mean heater period → `*_fold.tsv` |
| `la_fold2tau.py` | `a_fold.tsv [b_fold.tsv …]` | step plus two time constants, per file and jointly |

- **Storage:** evaluated curves, folds and plots in the repo under `docs/meas_2026-12/`. The DSView raw data (≈ 7.5 GB) are archived with gzip under `D:\fpga_meas\20_cdc_ringosc` and do not belong in the repo.

## 7. CI

`.github/workflows/20_cdc_ringosc_ci.yml` was generated by the generator as `.ci/20_cdc_ringosc_ci.yml` and moved separately into the repo root (workflow section 13).
