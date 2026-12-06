<!-- source: ../03_web_dashboard.md sha256:ce9fefc750915f05 -->
# 20_cdc_ringosc — Web dashboard

*Deutsche Fassung: [../03_web_dashboard.md](../03_web_dashboard.md)*

## 1. Architecture

| Part | File | Task |
| :--- | :--- | :--- |
| Backend | `sw/cdc_ringosc_web.py` | registers via `/dev/mem`, XADC via Linux IIO, evaluation (aliasing, Δt, drift fit, RNG statistics), history in memory, HTTP via `common/py/web_base.py` |
| Background | `EventPoller` (25 ms) | drain the event FIFO, collect RNG words (only with ≥ 32 new bits), record frequency and window result every 0.25 s, switch the steps of the heater group sequence; after `soft_reset` the time base restarts (`reset_time()`) |
| Dashboard | `sw/web_ui/index.html` | a single file, own canvas charts, no external libraries (board offline) |
| Mock | `--mock` | behavioral model of the registers with virtual time (see section 4) |

Polling: `/api/status` every 0.5 s, `/api/history` every 2 s, `/api/events` every 1 s, `/api/rng` every 2 s (only with RNG on). **Freeze** stops the display; the hardware keeps running.

The dashboard itself is in German.

## 2. Page layout

| Panel | Content | Controls |
| :--- | :--- | :--- |
| Ring frequency & die temperature | deviation in ppm around the median (blue), temperature (orange), dips < −400 ppm against the moving median (red). Key figures: frequency, delay/stage, temperature, VCCINT, tempco from the fit, number of dips | ring on/off, divider k (with edge rate and aliasing hint), 2 FF / 1 FF, clear history |
| Sampling window Δt | large Δt ± error of the last window; table: start, k, FF, edges/s, counted, expected, deviation, disagreements, Δt, temperature. Aliasing rows yellow | window length, start window, series k = 0 … 5 |
| Jitter RNG | correlation of adjacent bits (blue) and yield (purple dashed) over the sampling interval, green band ±2/√n. Key figures: ones, correlation, max. autocorrelation with lag, runs/expected, yield, bits/s, last words | RNG on/off, sampling interval, sweep (1/4/8/20 s per point, exp 0, 2, 4, 6, 8–15) |
| Hardware event log | last 60 entries with time, interval and flags RO, WIN, DONE, 1FF, FV, RNG, DIS, LVL; overflow/dropped; register line | log level, clear log, clear counters |
| BTI bar (from SW 0.4.0, below the header) | heater groups G0–G3, REF mode, park DUT, measurement gate, readback of CTRL2 (yellow "changed externally" when e.g. a script writes), DUT−REF in ppm live; from SW 0.5.0 "heating: continuous / periodic 21 ms … 42.9 s" and the period in the heater pill | button "group sequence": base, G0, pause, … G3, pause, all, pause with adjustable duration per section; the backend switches and logs the steps |

## 3. Screenshots (`HW 0x20020001` / `SW v0.3.1`, board)

The images date from before the BTI extension and do not yet show the BTI bar. New images require the bitstream of project 20 on the board.

Created with `./scripts/make_screenshots.sh --live`; every image checks its own content (`scripts/screenshot_hook.py`).

| Image | State | Self-check (live) |
| :--- | :--- | :--- |
| `01_20_cdc_ringosc.png` | overview, ring on, k = 5, RNG exp 13 | ring 108.3972 MHz, 49.83 °C, 66 points |
| `02_20_cdc_ringosc.png` | one window k = 1, 2 s | Δt 91.64 ps, count −39 ppm |
| `03_20_cdc_ringosc.png` | series k = 0 … 5 | aliasing only at k = 0, Δt 92.18 ± 0.52 ps |
| `04_20_cdc_ringosc.png` | drift (live without heating) | −1024 ppm/°C over 86 points, ΔT only 1.11 °C |
| `05_20_cdc_ringosc.png` | RNG sweep, 8 s per point | +0.62 (exp 0) … +0.02 (exp 15), see docs/en/01 section 4 |
| `06_20_cdc_ringosc.png` | event log with level at k = 20 | 60 rows with LVL changes |

![Overview](../images/01_20_cdc_ringosc.png)
![Series k = 0 … 5](../images/03_20_cdc_ringosc.png)

In the mock (`--mock`, CI) the validators also check values: tempco −480 … −320 ppm/°C after the simulated heating ramp, RNG correlation > 0.4 at exp 0 and < 0.1 at exp 15.

## 4. Mock and its limits

| Quantity | Model | Origin |
| :--- | :--- | :--- |
| Frequency | 108.6 MHz at 50 °C, −400 ppm/°C, +150 ppm/mV, 20 ppm noise per gate time | frequency from the board, coefficients **assumed** |
| Gate time | fixed 1 s grid from reset, value proportional to the ring's on-time, `freq_valid` stays set | as in the RTL |
| Measurement window | expected count incl. aliasing, Δt = 92.5 ps | from the board |
| RNG | phase of ro/2 advances by f · T<sub>s</sub> per sample, plus 100 ppm frequency noise per interval, von Neumann as in the RTL | noise parameters fitted to the board curve |
| Temperature | target via `/api/mock`, time constant 20 s | – |
| Level in the event log | only at the read instants (≈ 25 ms), not at the real edges | simplification |
| REF | +7300 ppm vs. DUT | from the board (04.12.2026) |
| Heater | −0.625 mV VCCINT per group, +0.5 °C per group | voltage from the board, temperature **assumed** |

`/api/mock` (only with `--mock`) sets target temperature and VCCINT and advances the virtual time (`skip_s`). This lets `test_sw.sh` and the mock screenshots run without waiting.

## 5. REST API

| Method | Path | Content |
| :--- | :--- | :--- |
| GET | `/api/status` | version, build, all registers decoded, `ro_hz`, `stage_delay_ps`, `async_toggle_hz`, `aliasing`, `temp_c`, `vccint_v`, `last_window`, `drift` |
| GET | `/api/events?since=ID&limit=N` | event log with decoded flags, `overflow`, `dropped` |
| POST | `/api/ctrl` | `ro_en`, `one_ff`, `div_k` (0–23), `rng_en`, `rng_exp` (0–15), `log_lvl`, `clear`, `soft_reset`, `clear_events` |
| POST | `/api/window` | `ms` (1–65535), starts a measurement window (ring must be on) |
| POST | `/api/history` | `n` (points), `clear` (`1` all, `"freq"` frequency only, `"windows"` windows only) → frequency history, windows, drift fit |
| POST | `/api/rng` | `clear` → statistics over the collected bits, `raw`, `cnt`, `yield` |
| POST | `/api/ctrl2` | from HW 0x2003: `heat_en` (0–15), `ref_mode` (`off`/`burst`/`cont`), `dut_dc`, `meas_exp` (0–15), from HW 0x2004 `heat_per` (0–12); locked while the group sequence runs |
| POST | `/api/heatseq` | `dwell_s` (1–60, default 5) starts the group sequence with REF continuous, `stop` aborts; always heats continuously (`heat_per` = 0) |
| POST | `/api/mock` | mock only: `temp_c`, `vccint_v`, `skip_s` |

Invalid values return HTTP 400 with an error text.

## 6. Tests (`scripts/test_sw.sh`)

- **A:** pure evaluation, with the board measurements of 03.12.2026 as regression (Δt 91–93.5 ps, count < 300 ppm off the expectation, aliasing only at k = 0), drift fit, RNG statistics.
- **B:** backend in the mock over HTTP: all routes, error cases, window, k series with aliasing, temperature ramp → tempco, RNG curve as on the board, event log.
- Regressions from commissioning: **B25** (no partial gate window after a ring pause), **B27** (no lost window with fast succession). Both with counter-check: they fail with the old code.
- **CALC:** the calculation functions in the dashboard (`// CALC-BEGIN` … `// CALC-END`) via Node against the Python evaluation.
- **C (from SW 0.4.0):** BTI bar and heater in the mock: CTRL2 field by field, group sequence, DUT−REF, periodic heating. State SW 0.5.1: `SW_TEST_OK (1193 Checks)`, `CALC_OK (10 Checks)`.
