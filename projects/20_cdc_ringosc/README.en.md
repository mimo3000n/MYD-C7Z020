<!-- source: README.md sha256:e6cfea0f753d9888 -->
# 20_cdc_ringosc — Ring oscillator, CDC sampling window, jitter RNG & heater experiment (MYD-C7Z020-V2)

*Deutsche Fassung: [README.md](README.md)*

On the **MYIR MYD-C7Z020-V2** (`xc7z020clg400-1`, AXI4-Lite at `0x43C00000`), a ring oscillator made of 15 LUTs is the first truly asynchronous signal source: all PS clocks come from the same crystal, the ring only from delays in LUTs and routing. The project uses it to measure what synchronizers do in practice: ring frequency and its drift with die temperature and VCCINT (XADC), edges behind a 2-FF synchronizer including aliasing above 100 MHz, the **sampling window between two parallel synchronizers** (Δt ≈ 92 ps), and a random number generator built from the jitter, with statistics that show its limits. Web dashboard at `http://192.168.50.2:8080`.

Since HW 0x2003/0x2004 there are also a second, identical ring **REF** for comparison, a **heater** of 4 × 4096 flip-flops at four distances from the rings (continuous or periodic), and **8 logic analyzer outputs on PMOD J13**. With these, the project shows how strongly a load slows down nearby logic through the supply, and separates voltage and heat by lock-in.

Created with `common/scripts/new_project.sh` from `18_d_flipflop` (first user of the generator), then rebuilt for the ring oscillator.

![Dashboard with RNG sweep from the board](docs/images/05_20_cdc_ringosc.png)

## Verified figures (`HW 0x20040000` / `SW v0.5.1`, Vivado 2026.2)

Build of 04.12.2026 (`vivado.log` 23:54), PS7 from `common/vivado/myir_ps7_preset.tcl`. Build check:

~~~text
CHECK: WNS=1.644 ns WHS=0.025 ns Latches=0 FDCE/FDPE=0 Ring-LUTs=15 Ring-BUFG=1 REF-LUTs=15 REF-BUFG=1 LOC=30 Heiz-FF=16384 SRL=0
CHECK-HEAT: G0=4096FF@Y109-134 G1=4096FF@Y79-104 G2=4096FF@Y45-70 G3=4096FF@Y0-18
~~~

| Metric | Value | Details |
| :--- | :---: | :--- |
| **Clock (`clk_fpga_0`)** | `100.000 MHz` | DUT and REF ring as separate clock groups (nominal period 5 ns, only for their dividers) |
| **Timing (setup)** | `WNS = +1.644 ns` | 0 failing endpoints |
| **Timing (hold)** | `WHS = +0.025 ns` | 0 failing endpoints |
| **Rings** | 2 × 15 LUTs, 2 × 1 BUFG | all 30 ring LUTs fixed by `LOC`: DUT `SLICE_X80Y130–133`, REF `X80Y136–139` |
| **Heater** | `16 384` FF in 4 groups | location per `CHECK-HEAT`; `build.tcl` checks that no heater FFs ended up in SRLs |
| **Latches / FDCE / FDPE** | `0 / 0 / 0` | otherwise `build.tcl` aborts |
| **CDC** | `report_cdc`: endpoints *waived* | intended A/B sampling and `div_k`, see `vivado/constraints_impl.xdc` |
| **Simulation** | `33/33` (`tb_cdc_ringosc`), `89/89` (`tb_axi_cdc_ringosc`) | `test_sw.sh`: 1193 + 10 checks |

Total utilization (LUTs, registers) is not in `vivado.log`. For comparison, the state without REF and heater (`0x20020001`): 818 LUTs, 998 registers, WNS +2.331 ns.

## Measurements on the board (03.12.2026)

State `0x20020001`, ring still freely placed. Since the fixed placement from `0x20030000`, DUT runs at ≈ 150.9 MHz (≈ 221 ps per stage); the values below apply to the old location.

| Quantity | Value | Remark |
| :--- | :--- | :--- |
| Ring frequency | 108.40 … 108.63 MHz | ±50 ppm from gate time to gate time, single dips down to −900 ppm |
| Delay per stage | ≈ 307 ps | LUT + routing, 1 / (2 · 15 · f) |
| Sampling window Δt (A vs. B) | **92.5 ± 1 ps** | same at k = 0, 1, 5 (3.4 … 108 M edges/s) |
| Aliasing at k = 0 | 91.4 instead of 108.6 M edges/s | count = 2 · f<sub>s</sub> − f, confirmed to 120 ppm |
| 1 FF instead of 2 FF | no measurable difference | metastability not visible in 9 · 10⁸ edges |
| Temperature coefficient | −560 … −1020 ppm/°C | fit over only 1–3.4 °C span; slow warming without heater on 05.12. gave only ≈ −85 ppm/°C (docs/en/01, section 6.3) |
| RNG correlation | +0.62 (10 ns) … ≈ 0 from 82 µs | transition between 20 and 80 µs sampling interval |
| Long-term drift | ≈ −1600 ppm in the first minutes | neither temperature nor VCCINT, no recovery after a 15 min pause |

## Measurements with REF, heater and logic analyzer (04./05.12.2026)

Measured with a DSLogic U3Pro16 on J13 (pinout in docs/en/01, section 5.2). Data and evaluations in [docs/meas_2026-12](docs/meas_2026-12/README.en.md).

| Quantity | Value | Remark |
| :--- | :--- | :--- |
| Synchronizer from outside | 1 FF: 0/1 pin clocks, 2 FF: 1/2 | boundary at 0.2–0.3 T after the clock edge, metastability invisible |
| Heater all groups, DUT step | −8154 ppm (near placement) vs. −3806 ppm (far) | XADC measures a ≈ 2.6 mV drop both times |
| Local voltage drop | ≈ 2.2 mV extra at the location of the rings | IR drop in the die's VCCINT network, invisible to the XADC |
| Fast component per group | −3477 / −2390 / −1564 / −877 ppm (G0 … G3) | falls with distance, groups superpose linearly (0.98) |
| Lock-in, time constants | τ₁ ≈ 25 ms, τ₂ ≈ 365 ms for all groups | the slow component changes sign with distance (+158 … −351 ppm) |
| G0 at 0.67 / 2.68 / 10.7 s period | same amplitudes, no negative heat component | near the heater group, a positive effect cancels the warming |
| DUT vs. REF | REF ≈ 6900 ppm faster, DUT reacts 10–19 % more strongly | manufacturing variation, not location |

## Functions

- **Ring:** 15 inversions (`LUT2` as NAND with enable + 14 × `LUT1`), `DONT_TOUCH`, `ALLOW_COMBINATORIAL_LOOPS`, output via `BUFG` only to the divider `ro_div`.
- **Frequency counter:** `ro/16` via a 2-FF synchronizer, gate time 1 s, resolution 16 Hz.
- **Measurement window:** `async_q = ro_div[k]` (k = 0 … 23) runs through two parallel synchronizers A and B. Counted are edges (`CDC_CNT`, behind 1 or 2 FF) and clocks with A ≠ B (`DIS_CNT`).
- **RNG:** raw bit every 2<sup>exp</sup> clocks (exp = 0 … 15) from `ro_div[0]`, von Neumann correction, `RNG_DATA`/`RNG_CNT`/`RNG_RAW`.
- **XADC:** temperature and VCCINT via the Linux IIO driver (`/sys/bus/iio/devices/iio:device0`), no own XADC in the PL.
- **Event log:** status word changes with 10 ns timestamp (`common/rtl/evt_log.v`), optionally with the synchronizer level.
- **REF ring (from 0x2003):** identical second ring right next to DUT. Both are counted in the same gate time; f<sub>DUT</sub>/f<sub>REF</sub> is free of the error of the 100 MHz clock. REF runs off, in the measurement gate or continuously; DUT can be parked outside the measurement gates (DC stress for a BTI experiment).
- **Heater (from 0x2003):** 4 groups of 4096 FF each that toggle in every clock, each group in its own Pblock at a different distance from the rings. From 0x2004 also periodic (square wave 21 ms … 42.9 s) as lock-in reference.
- **Logic analyzer outputs (from 0x2003):** `la[7:0]` on J13: `async_q`, `sync_lvl`, clock via `ODDR`, DUT/1024, REF/1024, measurement gate, heater phase, measurement window.

## Limitations

- The ring frequency differs with every build (placement) and cannot be analyzed by Vivado. Outside the divider, the ring is only a data signal.
- `DIS_CNT` measures the delay difference of the two sampling paths, **not** the metastability window itself; that is orders of magnitude smaller.
- The RNG passes only simple tests (bias, correlation, runs, χ²), and only from ≈ 80 µs sampling interval (≈ 3000 bit/s). It is not a cryptographic random number generator.
- Mock: ring, drift and RNG behavior are models with parameters fitted to the board measurements (see docs/en/03).
- The dashboard screenshots are still from `0x20020001` / `v0.3.1` and do not show the BTI bar.
- The heater changes voltage and temperature at the same time. Which process lies behind the positive slow component near G0 is a working hypothesis (docs/en/01, section 6.2).

## Documentation

| File | Content |
| :--- | :--- |
| [docs/en/01_general_description.md](docs/en/01_general_description.md) | theory and all measurement results |
| [docs/en/02_verilog_deep_dive.md](docs/en/02_verilog_deep_dive.md) | modules, register map, constraints, testbenches |
| [docs/en/03_web_dashboard.md](docs/en/03_web_dashboard.md) | dashboard, screenshots, REST API, mock |
| [docs/en/04_workflow.md](docs/en/04_workflow.md) | deviations from the common workflow |
| [docs/images/README.md](docs/images/README.md) | screenshot log (automatic) |
| [docs/meas_2026-12/README.en.md](docs/meas_2026-12/README.en.md) | measurement data December 2026: folds, curves, plots |
