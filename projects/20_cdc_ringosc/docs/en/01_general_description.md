<!-- source: ../01_allgemeine_beschreibung.md sha256:4257f4dd98a4ce15 -->
# 20_cdc_ringosc — General description and measurement results

*Deutsche Fassung: [../01_allgemeine_beschreibung.md](../01_allgemeine_beschreibung.md)*

## 1. Why a ring oscillator

A synchronizer protects against signals whose edges have no fixed relationship to the clock. On the MYD-C7Z020 such a signal is hard to come by: `FCLK0–3`, the ARM clocks and therefore every GPIO toggled by Linux come from the same PS reference crystal. An AXI write access (like the "button" in the dashboard) is synchronous to `clk_fpga_0` anyway.

A ring oscillator, in contrast, is a truly independent source: an odd number of inverters in a loop whose frequency depends only on the delays of LUTs and routing, i.e. on placement, temperature and VCCINT. Here there are 15 inversions. At f ≈ 108.5 MHz this gives a delay of 1 / (2 · 15 · f) ≈ **307 ps per stage** for LUT and routing together.

The ring may serve as a clock for one single purpose only: the divider `ro_div` (24 bit). Everything else sees it as a data signal behind synchronizers.

## 2. What is measured

| Measurement | Principle |
| :--- | :--- |
| Frequency | `ro/16` via 2-FF synchronizer, rising edges per 1 s gate time |
| Edges behind the synchronizer | `async_q = ro_div[k]` toggles at f / 2<sup>k</sup>, counted in the measurement window |
| Sampling window Δt | two parallel first stages A and B sample the same `async_q`; clocks with A ≠ B are counted |
| Randomness | raw bits from `ro_div[0]` every 2<sup>exp</sup> clocks, von Neumann correction |
| Drift | frequency vs. XADC temperature and VCCINT, linear fit |

### 2.1 Aliasing at k = 0

At k = 0, `async_q` toggles at 108.6 M edges/s, more often than the synchronizer can sample at 100 MHz (Nyquist). The sampled level then changes only in some of the clocks. With x = (edge rate / f<sub>s</sub>) mod 2, the counted rate is f<sub>s</sub> · x for x ≤ 1 and f<sub>s</sub> · (2 − x) above, so at k = 0 it is **2 · f<sub>s</sub> − f ≈ 91.4 M/s**. Measured: 914 307 145 edges in 10 s, expected 914 417 312 (with f = 108.558 MHz from the k=5 run), deviation −120 ppm. From k = 1 (54 M edges/s) the synchronizer counts every edge: 542 748 087 vs. 542 782 640 expected (−64 ppm, which is the frequency drift during the measurement).

One consequence: in the aliasing range a frequency error acts on the count amplified and with opposite sign (factor f / (2 · f<sub>s</sub> − f) ≈ 1.19).

### 2.2 The sampling window between A and B

If an edge of `async_q` falls between the sampling instants of A and B, the two disagree for one clock. The probability of this per edge is Δt / T<sub>clk</sub>. Rearranged:

> **Δt = disagreements ÷ true edges × 10 ns**, true edges = f / 2<sup>k</sup> × duration

The *true* number of edges comes from the measured ring frequency, not from `CDC_CNT`; otherwise k = 0 would be distorted by aliasing.

| k | edges/s | true edges (10 s) | disagreements | Δt |
| :-: | ---: | ---: | ---: | ---: |
| 0 (2 FF) | 108.6 M | 1 085 582 688 | 10 043 939 | 92.52 ps |
| 0 (1 FF) | 108.5 M | 1 085 471 040 | 10 065 015 | 92.73 ps |
| 1 | 54.3 M | 542 782 640 (true; counted 542 748 087) | 4 971 673 | 91.60 ps |
| 5 | 3.39 M | 33 924 459 | 313 902 | 92.53 ps |

Four measurements over a factor of 32 in edge rate give **92.5 ± 1 ps**. With millions of events the statistical error is tiny (≈ 0.03 ps at k = 0). The spread of ±1 ps is a small systematic effect.

What Δt means: the difference in the delays from `async_q` to the two FFs plus the difference in clock arrival at A and B, as Vivado placed them. It is **not** the metastability window of an FF; for the 7 series that is orders of magnitude smaller.

The real lesson: at k = 0, A and B disagree in **1.1 % of all clocks**, although both synchronize "the same" asynchronous bit. That is why an asynchronous signal is never distributed to two separate synchronizers (reconvergence). Logic that evaluates both copies sees states that never existed. Vivado correctly reports this circuit as `CDC-1 … unknown CDC circuitry`. Here it is intended and documented with `create_waiver`.

### 2.3 1 FF vs. 2 FF

In 1-FF mode the counting path sits directly behind the first stage. Measured at k = 0: 914 346 802 vs. 914 307 145 edges. The difference of 0.004 % is fully explained by the ring frequency at that moment (108.547 instead of 108.558 MHz). Metastability that propagates into the count is **not visible** in 9 · 10⁸ edges. That is the expected result and exactly why two FFs are enough in practice.

## 3. Frequency, temperature and VCCINT

### 3.1 Short term

From gate time to gate time (1 s) the frequency varies by about ±50 ppm. In addition there are single dips down to −900 ppm for exactly one gate time, too fast for temperature. They are probably short voltage dips caused by load on the PS or DDR, which the XADC with its averaging (VCCINT 1.0034 ± 0.0008 V, one LSB) does not resolve. The dashboard marks such dips in red.

### 3.2 Temperature coefficient

| Measurement | Points | Temperature span | Fit |
| :--- | ---: | ---: | ---: |
| Hair dryer test 16:39 | 542 | 3.4 °C | −563 ppm/°C |
| Screenshot run 17:33 | 86 | 1.1 °C | −1024 ppm/°C |

The sign is clear: LUT delays get longer with temperature, the frequency drops. The magnitude is still uncertain, because the spans are small compared with the XADC resolution of 0.12 °C and with the dips. A side discovery: the hair dryer *cooled* the chip (49.8 → 48.2 °C). Air that has cooled to below 50 °C after a few centimeters takes heat away from a 50 °C chip. For a real heating test, hold the dryer very close or cover the board.

Addendum 05.12.2026: slow warming without heater (board covered, 10 min, ΔT 1.23 °C) gave a fit of only ≈ −85 ppm/°C, with an uncertainty of roughly ±100 ppm/°C. Temperature and VCCINT move together and are hard to separate in the fit. The hair dryer values come from short cooling phases and are probably also influenced by the voltage (section 6.3).

### 3.3 Open question: long-term drift

| Time | Frequency | Temperature |
| :--- | ---: | ---: |
| 16:11 (first power-up) | 108.63 MHz | 49.5–50.1 °C |
| 16:12–16:13 | 108.55 MHz | – |
| 16:30 | 108.47 MHz | 49.5 °C |
| 16:39 | 108.49 MHz (mean) | 49.0 °C |
| 17:00 (after 15 min off) | 108.49 → 108.45 MHz | 48.7 °C |
| 17:33 | 108.40 MHz | 49.8 °C |

The drop of ≈ −1600 ppm in the first minutes fits neither the temperature (at 49 °C the frequency should even be higher) nor VCCINT. Ruled out are self-heating (no jump in the seconds after power-up) and BTI *with* recovery (no higher start frequency after a 15 min pause). Possible is the *permanent* part of BTI on the very first stress of exactly these transistors. This can be tested with a build that places the ring in an unused region via Pblock: if it starts high there and falls in the first minutes, BTI is likely.

State 06.12.2026: since HW 0x20030000 both rings are fixed by `LOC` (DUT `SLICE_X80Y130–133`, REF `X80Y136–139`), and REF runs along for comparison. With `dut_dc`, DUT can be parked outside the measurement gates (DC stress). The actual long-term test over hours is still pending. The heater measurements in section 6 show, however, that just a few millivolts of local voltage drop amount to thousands of ppm. Besides BTI, a changed load on the PS or DDR is therefore also a possible cause of the −1600 ppm.

## 4. Randomness from jitter

![RNG sweep from the board](../images/05_20_cdc_ringosc.png)

| Sampling interval | exp | Correlation of adjacent bits |
| ---: | :-: | ---: |
| 10 ns | 0 | +0.62 |
| 40 ns | 2 | +0.85 |
| 160 ns | 4 | −0.88 |
| 640 ns | 6 | −0.64 |
| 2.56 µs | 8 | −0.10 |
| 5.12 µs | 9 | +0.28 |
| 10.2 µs | 10 | −0.19 |
| 20.5 µs | 11 | −0.18 |
| 41 µs | 12 | −0.05 |
| 82 µs | 13 | +0.02 |
| 164 µs | 14 | ±0.00 |
| 328 µs | 15 | +0.02 |

(Screenshot run 17:33, 8 s per point; two earlier runs with 20 s per point show the same curve.)

The fraction of ones is 0.50 everywhere, because von Neumann removes the *bias*. It does not help against *correlation*. At short intervals the phase between ring and clock advances almost deterministically by the same fraction per sample. The bits follow a pattern (beat), and the sign of the correlation jumps with the fraction (+0.85 at exp 2, −0.88 at exp 4, +0.28 at exp 9).

It only becomes random when the phase uncertainty over one sampling interval reaches a noticeable part of the period of ro/2 (18.4 ns). With white period jitter alone this would take roughly a third of a second. The transition is observed at 20–80 µs, however. It is plausible that slow frequency fluctuations dominate (supply, temperature, 1/f noise): 50–100 ppm over 80 µs give 4–8 ns phase error. This is an estimate, not a proof.

Consequences:

- Usable (by these simple tests) only from exp ≈ 13, i.e. ≈ 3000 bit/s.
- If the randomness comes from supply fluctuations, it can be influenced from outside. Published attacks on ring oscillator TRNGs by frequency injection show exactly that (Markettos & Moore, CHES 2009). Real TRNGs combine many rings or use special circuits and continuous health tests.
- The model in the mock (phase + 100 ppm frequency noise) matches the curve and makes a prediction: at exp 8 the von Neumann yield should be almost zero (0.01 instead of 0.25), because almost only equal bit pairs occur. The dashboard shows the yield as a purple curve.

## 5. Second ring and measurement from outside

### 5.1 REF, measurement gate and DC stress (from HW 0x20030000)

REF is an identical second ring with its own 4-bit divider, three rows above DUT. Both are counted in the same gate time (`REF_CNT`, in the measurement gate additionally `S_DUT`/`S_REF`). The ratio f<sub>DUT</sub>/f<sub>REF</sub> is free of the error of the 100 MHz clock, and everything that affects both rings equally cancels out. REF runs ≈ 6900 ppm faster than DUT, although both are built and placed the same way: manufacturing variation. With the fixed placement DUT runs at ≈ 150.9 MHz instead of the earlier ≈ 108.5 MHz (≈ 221 instead of 307 ps per stage): the delay depends strongly on the routing.

Measurement gate: every 2<sup>`meas_exp`</sup>-th gate time is a measurement gate. With `dut_dc`, DUT stands still outside the measurement gates; that is DC stress for a BTI experiment. REF runs optionally not at all, only in the measurement gate (`ref_burst`) or continuously (`ref_cont`).

### 5.2 Logic analyzer on J13

Eight signals go to PMOD J13 (LVCMOS33, `vivado/pmod_j13_la.xdc`). On this board pins 9/10 are GND and pins 11/12 are 3.3 V, pin 1 is at the triangle. This differs from the Digilent standard, so check the schematic before connecting.

| J13 | Signal | J13 | Signal |
| :-: | :--- | :-: | :--- |
| 1 | `async_q` | 2 | REF ÷ 1024 |
| 3 | `sync_lvl` | 4 | measurement gate |
| 5 | clock 100 MHz via `ODDR` | 6 | heater phase (lock-in reference) |
| 7 | DUT ÷ 1024 | 8 | measurement window running |

Measurement 04.12.2026 (HW 0x20030000, DSView 1 GHz, 74 edges each): the synchronizer takes over at the first clock edge after the asynchronous edge, every further FF costs exactly one clock. In 1-FF mode the script counted 0 pin clocks (21.6 %, phase 0–0.2 T) or 1 (78.4 %), in 2-FF mode 1 (28.4 %, 0–0.3 T) or 2 (71.6 %). The boundary is the sampling instant at the pins, about 2–3 ns after the clock edge. Metastability remains invisible; it acts in the ps range. Evaluation: `scripts/la_latency.py`.

Side finding: in stream mode with 100 MHz sampling, the 100 MHz clock appeared as a beat pattern. The analyzer samples a foreign clock and reads random values near the edge, which is exactly the CDC problem without a synchronizer.

## 6. Heater: voltage, location and heat

The heater consists of 4 groups of 4096 FF each that toggle in every clock. Each group sits in its own Pblock at a different distance from the rings (`CHECK-HEAT`):

| Group | Location (Y) | Distance to DUT |
| :-: | :-: | :-: |
| G0 | 109–134 | ≈ 10 rows |
| G1 | 79–104 | ≈ 40 |
| G2 | 45–70 | ≈ 75 |
| G3 | 0–18 | ≈ 120 |

With 3600 FF sites, the Pblocks were too small for 4112 FFs per group; Vivado therefore made them soft instead of aborting. Only `CHECK-HEAT` reports the real location.

### 6.1 Group sequence: location matters (04.12.2026, HW 0x20030001)

The dashboard switches base, G0, pause, … G3, pause, all, pause. Measured via J13 (DUT ÷ 1024, REF ÷ 1024, heater phase) in 10 ms windows, resolution ≈ 2 ppm. "Fast" is the mean 10–30 ms after switching on, "old" the run with the earlier placement, where all groups sat far down.

| Group | DUT fast | DUT fast old | DUT/REF |
| :-: | ---: | ---: | :-: |
| G0 | −3477 ppm | −965 ppm | 1.19 |
| G1 | −2390 ppm | −897 ppm | 1.19 |
| G2 | −1564 ppm | −883 ppm | 1.13 |
| G3 | −877 ppm | −749 ppm | 1.10 |
| all | −8154 ppm | −3806 ppm | 1.16 |

- The fast component falls with distance, ≈ 36 ppm per row between G0 and G1, ≈ 14 ppm between G2 and G3. On top comes a base of ≈ 600–800 ppm via regulator, package and board.
- The XADC sees the same drop of ≈ 2.6 mV in both placements. With ≈ 1700 ppm/mV from the single step, however, the rings correspond to ≈ 2.2 mV (old) vs. ≈ 4.8 mV (new). The difference of ≈ 2.2 mV drops locally in the VCCINT network (IR drop); the XADC does not see it.
- The groups superpose linearly: the sum G0–G3 reaches 98 % of "all".
- DUT reacts 10–19 % more strongly than REF to every group. That is a property of DUT, not of the location.

When switching off, DUT rises within 2 ms, sags by ≈ 1000 ppm at 4–6 ms and has settled after ≈ 9 ms: the regulation of the supply. Then follows the slow cooling. Evaluation: `scripts/la_heatstep.py`, `scripts/la_heatgroups.py`.

### 6.2 Lock-in: two time constants and a sign change (05.12.2026, HW 0x20040000)

Without the heater, the base frequency wanders by ±100 ppm within a few seconds. Heat components of a few 100 ppm therefore cannot be determined cleanly from single steps. From 0x2004 the heater heats periodically (`heat_per`, square wave with a period of 2<sup>n+20</sup> clocks), J13-6 shows the phase. `scripts/la_lockin.py` folds the capture onto a mean period, `scripts/la_fold2tau.py` fits a step and two time constants. Test with synthetic data: amplitudes hit to 2–3 %, time constants to ≈ 10 %.

Each group alone, period 2.68 s, ≈ 20 periods, values for DUT:

| Group | fast (step + τ₁) | slow (τ₂ ≈ 365 ms) | residual rms |
| :-: | ---: | ---: | ---: |
| G0 | −3413 ppm | +158 ppm | 34 ppm |
| G1 | −2433 ppm | −79 ppm | 32 ppm |
| G2 | −1714 ppm | −287 ppm | 34 ppm |
| G3 | −804 ppm | −351 ppm | 33 ppm |

- Two common time constants (τ₁ ≈ 25 ms, τ₂ ≈ 365 ms) fit as well as an individual fit per group; the residual is at the noise floor.
- The fast component confirms the group sequence to 2–5 %.
- The slow component **changes sign with distance**. For the far groups it is normal warming (ring slower). For G0, where warming should be strongest, it is positive.
- G0 with 0.67 s, 2.68 s and 10.7 s period gives the same amplitudes (common τ₁ ≈ 21 ms, τ₂ ≈ 193 ms). A negative heat component as with G3 is missing even with 5.4 s heating time.

Conclusion: at least three processes are at work, A (+, ≈ 20 ms, near), B (+, ≈ 190 ms, near) and C (−, ≈ 0.5 s, everywhere). Near G0, a positive effect cancels the warming even over seconds. The hypothesis "positive component proportional to the local voltage drop" is refuted (G2 should have had −250 to −180 ppm, measured −433 ppm in the individual fit).

Working hypothesis, not proven: the heater FFs draw their current in spikes at every clock edge, and these dynamic dips are more tightly confined in space than the uniform voltage drop. When the group warms up, its transistors switch more slowly, the spikes become flatter, and the nearby rings get faster again, in step with the warming.

### 6.3 Temperature coefficient without heater (05.12.2026)

Board covered, ring and REF continuous, heater off, 10 min: ΔT 1.23 °C (≈ 53.4 → 54.6 °C), ΔVCCINT 2.2 mV, fit ≈ −85 ppm/°C. The frequency wanders by ±150 ppm without a recognizable trend, which at 1.2 °C swing corresponds to roughly ±100 ppm/°C. All that can be stated: with slow warming the ring depends only weakly on temperature, more like 0 to −200 ppm/°C.

Open: at −85 ppm/°C, the slow component C of G3 (≈ −350 ppm) would need about 4 °C warming of the rings. Whether C really is the warming of the die therefore remains open. The second run with G0 running continuously is pending; according to the working hypothesis, the temperature coefficient should then be clearly less negative.

### 6.4 Lessons

- A heater changes voltage and temperature at the same time; here the voltage clearly dominates.
- A ring oscillator is a sensitive sensor for the local voltage drop and sees processes that the XADC does not resolve.
- A Pblock that is too small does not abort the build but becomes soft. The actual placement must be checked.
- Against irregular drift, subtracting it out does not help; measuring in your own rhythm does (lock-in).
- A model with too few time constants gives mixed values that can look like a trend.

## 7. Next steps

| Idea | What it shows |
| :--- | :--- |
| Temperature coefficient with G0 running continuously, longer and more tightly covered (ΔT ≥ 2 °C) | working hypothesis from 6.2: less negative with G0 |
| Long-term test with `dut_dc` over hours, REF as comparison | BTI, origin of the −1600 ppm |
| A/B FFs placed far apart by `LOC` | Δt grows measurably with distance: delay across the die |
| Finer RNG sweep exp 10 … 13 | location of the transition, from that the effective phase noise |
| PMOD: real button (project 18 as comparison) | real bouncing with 10 ns resolution |
| PMOD: foreign clock (ESP32, function generator) | beat near multiples of 100 MHz |
