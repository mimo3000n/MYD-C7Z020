<!-- source: ../01_allgemeine_beschreibung.md sha256:a2d4f53964e26edf -->
# 19_ttl_7474 — General description

*Deutsche Fassung: [../01_allgemeine_beschreibung.md](../01_allgemeine_beschreibung.md)*

The 74x74 contains two edge-triggered D flip-flops with asynchronous preset and clear (both active low). Project 19 models each half twice: as a **6-NAND gate model** with gate delay and as a **behavioral model** with a setup/hold window. Both run in parallel on the same inputs; wherever they disagree, `MISM_CNT` counts it.

Project 18 built the D flip-flop as master-slave from two D latches. The 7474 is built differently: three cross-coupled SR latches made of six NAND3 gates. Setup, hold, propagation delay and metastability follow from this structure instead of being given as parameters.

## The device

![74HC74 in a PDIP-14 package, top view with pinout](../images/74hc74_pinout.svg)

Two independent D flip-flops in a 14-pin package, pin 7 = GND, pin 14 = VCC. The notch marks the side of pin 1; pins are counted counterclockwise from there. Exactly this package goes onto the breadboard at PMOD J13 in phase 2. The HC family operates from 2 V to 6 V and therefore runs directly from the 3.3 V of the PMOD.

## The 6-NAND structure (SN7474 logic diagram)

| Gate | Inputs | Role |
| :---: | :--- | :--- |
| G1 | PRE_n, G4, G2 | input latch, upper |
| G2 | G1, CLR_n, CP | /S for the output latch |
| G3 | G2, CP, G4 | /R for the output latch |
| G4 | G3, CLR_n, D | input latch, lower, reads D |
| G5 = Q | PRE_n, G2, G6 | output latch |
| G6 = /Q | G5, G3, CLR_n | output latch |

With CP = 0, G2 = G3 = 1, the output latch holds, and G4/G1 follow D (G4 = /D, G1 = D). When CP rises, exactly one of G2 or G3 falls to 0 and sets the output latch. The fallen gate then blocks its neighbor: D may change freely while CP = 1, Q stays.

In the FPGA, each gate is a register that takes the NAND of its inputs from the previous clock in every clock. One gate step therefore takes 10 ns (`rtl/ttl7474_nand.v`). The default delay is one step; from HW `0x1902` on it can be made longer (section "Gate delay").

## Function table (datasheet)

| PRE_n | CLR_n | CP | D | Q | /Q |
| :---: | :---: | :---: | :---: | :---: | :---: |
| L | H | X | X | H | L |
| H | L | X | X | L | H |
| L | L | X | X | H* | H* |
| H | H | ↑ | H | H | L |
| H | H | ↑ | L | L | H |
| H | H | L | X | Q0 | /Q0 |

H*: Q and /Q are both 1. This state does not persist once PRE_n and CLR_n return to 1.

## What the gate model shows (simulation and board agree)

| Quantity | Value (gate steps of 10 ns) | Cause |
| :--- | :---: | :--- |
| CP→Q rising (t_PLH) | 2 | G2 falls, then G5 |
| CP→Q falling (t_PHL) | 3 | G3 falls, then G6, then G5 |
| Setup for D = 1 | 1 | D must have passed G4 |
| Setup for D = 0 | 2 | D must have passed G4 **and** G1 |
| Hold | 0 | the fallen gate blocks immediately |

The SN74LS74 datasheet shows the same asymmetry: t_PHL is larger than t_PLH, and D = 0 needs more setup time than D = 1.

The third input of G3 (G4) looks redundant in the settled state. It prevents a glitch on /Q, however, when D = 1 is clocked again while Q = 1. The testbench checks this (A6), and a counter-test without this connection fails exactly there.

## Races and metastability

If the change of D falls exactly into the critical gate step (D = 1 in the clock of the edge, D = 0 one step earlier), the output latch ends up with Q = /Q and **oscillates forever in the ideal model**, with a period of 20 ns. The same happens when PRE_n and CLR_n are released at the same time. A gate with perfect symmetry never leaves the unstable equilibrium; only noise decides.

With `jit_en`, every gate skips a step with probability p in each step (xorshift64). Every race then resolves, after a random time. Measured on the board, 3000 races each (`hw_smoke.sh --runs 3000 --jit-p N`):

| p per gate | P(Q = 1) | τ (steps) | τ (ns) | unresolved after 64 steps |
| :---: | :---: | :---: | :---: | :---: |
| 1/2 | 0.572 | 2.74 | 27.4 | 0 |
| 1/4 | 0.671 | 2.11 | 21.1 | 0 |
| 1/8 | 0.802 | 4.30 | 43.0 | 0 |
| 1/16 | 0.889 | 8.09 – 8.60 | 81 – 86 | 2 (expected 1.1 – 1.8) |

- **Exponential decay:** the probability of still being undecided after t follows e^(−t/τ). This is where the well-known MTBF formula for synchronizers comes from, MTBF = e^(t_r/τ) / (T₀ · f_clk · f_data). The two unresolved cases at p = 1/16 are not a fault but exactly this statistic.
- **τ has a minimum:** more noise breaks the symmetry faster (τ falls), but more skipped steps slow every gate down (τ rises again). At p = 1/2 a gate switches only every second step on average.
- **P(Q = 1) is not 0.5:** the 6-NAND structure is not symmetric. The weaker the noise, the more the structure decides.

## Gate delay: transport or inertial

From HW `0x1902` on, all twelve gates share a delay of n steps (CTRL `[15:12]`, 1 … 15; 0 acts as 1). CTRL `[7]` selects how a gate applies this delay:

- **Transport:** the output is the NAND value from n steps earlier (a 14-bit shift register per gate). Every pulse gets through, even one of a single step.
- **Inertial:** a gate takes a new value only after it has been present for n steps without interruption (a counter per gate). Shorter pulses are swallowed. Real CMOS gates behave roughly like this, because a load capacitance has to be recharged first.

At n = 1 both models are equal and match `0x1901` exactly. With n, the stimulus lead-in (16 + 16n) and run-out (48 + 16n), the oscillation limit (256n steps) and the length of `soft_reset` (8n clocks) grow as well.

**Race window at n = 4** (sweep D → 1, offset −16 … +12; simulation, mock and board agree):

| Model | Pattern | Offsets that oscillate |
| :--- | :--- | :---: |
| Transport | `N×13 X×7 A×9` | −3 … +3 |
| Inertial | `N×16 X A×12` | only 0 |

With transport delay, partial pulses run through the latches at offsets close to the edge and start a race. With inertial delay they are swallowed, and the critical window stays one step wide, as at n = 1. A CP pulse of 2 steps at n = 4 shows the same: with transport it catches the output latch, which then oscillates forever without noise; with inertial delay nothing happens. Releasing PRE_n and CLR_n together makes both models oscillate, because there is no short pulse to filter out, only a symmetric conflict.

**Metastability and delay** (board, jitter p = 1/4, 1000 races each via `/api/meta`):

| n | Model | τ (steps) | τ (gate delays) | P(Q = 1) | unresolved |
| :---: | :--- | :---: | :---: | :---: | :---: |
| 1 | both | 2.21 | 2.21 | 0.679 | 0 |
| 2 | transport | 7.10 | 3.55 | 0.878 | 0 |
| 4 | transport | 19.67 | 4.92 | 0.982 | 12 |
| 8 | transport | 52.83 | 6.60 | 0.990 | 98 |
| 2 | inertial | 2.70 | 1.35 | 0.625 | 0 |
| 4 | inertial | 3.76 | 0.94 | 0.557 | 0 |
| 8 | inertial | 5.60 | 0.70 | 0.497 | 0 |

- **The two models diverge:** with transport, τ grows roughly like 2.4 · n^1.5 steps, so resolving gets slower even when counted in gate delays. With inertial delay, τ grows only like 1.9 · √n steps and drops below one gate delay. Both laws are fitted to four points, not derived.
- **Interpretation:** with transport, the feedback loop can carry a pattern of several short pulses that must die out one by one. With inertial delay, only what lasts at least n steps survives in the loop; a race is usually decided within one gate delay.
- **P(Q = 1):** with transport, the asymmetric 6-NAND structure decides the outcome almost completely (0.99 at n = 8). With inertial delay, P(Q = 1) approaches 0.5 and the noise decides.
- **MTBF:** the run-out grows linearly with n, but τ with transport grows like n^1.5. That is why 98 of 1000 races remain unresolved at n = 8. The same applies to synchronizers: slower gates need a disproportionately longer resolution time.
- **Histogram:** at n = 4 with inertial delay the distribution has two peaks. Some races resolve after a few steps, the rest only from about 5n; the fit starts at k = 5n (screenshot 08 in [03](03_web_dashboard.md)).

## Delay per gate and edge (from HW 0x1903)

With GDLY (0x40, bit 31) every gate G1 … G6 gets its own delay for the rising and the falling edge, 1 … 4 steps each; FF1 and FF2 share the values. The common delay from CTRL no longer applies.

- **Transport with two edges:** the output is `tap(↑) OR tap(↓)` if the rising delay is not longer than the falling one, otherwise `tap(↑) AND tap(↓)`. A rising edge appears after ↑ steps, a falling edge after ↓ steps; a pulse shorter than the difference is swallowed. VHDL and Verilog simulators with separate rise and fall delays behave the same way.
- **Inertial:** the new value must be present for ↑ steps (towards 1) or ↓ steps (towards 0) without interruption.
- Stimulus and oscillation limit then use a fixed n = 4; the τ fit starts at 5 × the mean configured delay.

**Board measurement** (sweep D → 1, −8 … +8, no jitter; then 1000 races with p = 1/4 in the middle of the window; "↑/↓" for the one changed gate, all others 1/1):

| Setting | Race window | P(Q = 1) | τ (steps) |
| :--- | :---: | :---: | :---: |
| all 1/1 | 0 | 0.68 | 2.4 |
| G1 3/3 · G2 3/3 · G4 3/3 | 0 | 0.70 · 0.70 · 0.67 | 3.9 · 3.9 · 4.2 |
| G3 3/3 | **+2** | 0.78 | 3.3 |
| G1 4/1 · G2 1/4 | 0 | **0.52 · 0.52** | 2.7 · 2.7 |
| G3 4/1 | 0 | 0.64 | 2.3 |
| G4 1/4 | **−3** | **0.35** | 3.0 |
| G1 1/4 · G2 4/1 · G3 1/4 · G4 4/1 | **none** | – | – |
| G5, G6 (3/3, 4/1, 1/4) | 0 | 0.66 … 0.69 | 2.3 … 3.0 |

- **Only the input latches decide.** G5/G6 merely take over the result. Cross-check with 3000 races: all 1/1 0.677 and 0.683, G5 3/3 0.664, G6 3/3 0.685 (±0.009 each) – no difference beyond the noise. In the mock, with the same random stream, the values are exactly equal.
- **G1/G2 mirror each other:** a slow rise of G1 acts like a slow fall of G2 (both 0.52), and G1 1/4 removes the window just like G2 4/1. G1 and G2 together form the latch on the CP side. In the G3/G4 pair, G3 1/4 and G4 4/1 remove the window; the other two directions are not mirror images (G3 4/1 stays at 0, G4 1/4 jumps to −3).
- **Moving the window or tilting the probability:** for G3/G4 the delays mainly shift setup and hold. Only for G1/G2 does the window stay in place while P(Q = 1) still moves towards 0.5 – a preference in the proper sense. Anyone who measures a preference at a fixed offset must therefore first check whether the window has simply moved.
- **When the window disappears,** no offset oscillates at step resolution (10 ns). A real chip would still have a window, just narrower than one step.
- **τ** grows when a slow gate sits in the feedback loop of an input latch (3/3 in G1 … G4: 3.3 … 4.2). A single slow edge away from the race hardly changes τ.

## Unrest profile (from HW 0x1904)

For FF1 the core records, for every stimulus, **where** and **how long** it was restless: changes per gate (6 × 5 bits), the clock of the last change in the input latch G1 … G4 and in the output latch G5/G6, and the restless steps with G2 = 0 (G2 = 0 sets Q = 1). `/api/meta` summarizes this over all resolved races.

**Board measurement** (race D → 1 at p = 1/4, 1000 races each, transport n = 8: 300; times in clocks after the CP edge):

| Setting | P(Q = 1) | Changes G1 · G2 · G3 · G4 · G5 · G6 | Input settled | Output after (min … max) | P(Q = 1) if G2 mostly 0 / otherwise |
| :--- | :---: | :--- | :---: | :---: | :---: |
| all 1/1 | 0.70 | 1.6 · 1.2 · **2.2 · 2.2** · 1.0 · 0.9 | 5.4 | +1.8 (−7 … 7) | 1.0 (89) / 0.67 (911) |
| G1 4/1 | 0.51 | 0.8 · 0.7 · 2.0 · 2.0 · 0.6 · 0.6 | 6.7 | +2.3 (−6 … 9) | 1.0 (2) / 0.51 (998) |
| G3 4/1 | 0.63 | 1.4 · 1.1 · 2.7 · 2.6 · 0.9 · 1.0 | 6.6 | +0.9 (−5 … 7) | 1.0 (303) / 0.47 (697) |
| G4 1/4, offset −3 | 0.32 | 0.8 · 0.6 · 1.6 · 1.3 · 0.5 · 0.5 | 4.4 | +0.4 (−9 … 7) | 1.0 (28) / 0.31 (972) |
| G5 3/3 | 0.67 | 1.7 · 1.3 · 2.2 · 2.2 · 1.1 · 0.9 | 5.4 | **+4.6** (0 … 10) | 1.0 (468) / 0.37 (532) |
| Transport n = 8 | 1.00 | 7.5 · 7.3 · 8.5 · 9.3 · 6.3 · 6.6 | 99.6 | +8.0 (−25 … 30) | 1.0 / 1.0 |

- **The race runs in the input latch.** G3/G4 change about twice as often as G5/G6, on the board as in the mock.
- **A slow G5 only shifts the output.** With G5 3/3 the input latch settles just as early (5.4), but the output 2.8 clocks later. This is the timing side of "only the input latches decide".
- **"Output after" can be negative.** G1 or G4 sometimes still change when Q has long settled; these changes no longer reach Q.
- **G2 predicts the outcome in one direction only.** If G2 is mostly 0 during the unrest, the race ends with Q = 1 in every setting. The reverse does not hold. With G5 3/3 the share "G2 mostly 0" rises from 9 % to 47 %, because the unrest lasts longer at the slow output while G2 is already 0.
- **Oscillation trains only appear with long delays.** With unit delay Q changes only about once on average; a "frequency" cannot be measured there. With transport n = 8 the gates change 6 … 9 times in about 100 clocks. Roughly estimated, that is a period of about 22 clocks, i.e. 2 … 3 gate delays.

## Behavioral model

`rtl/ttl7474_beh.v` takes over the model from the old core of project 19: Q loads D on the edge, PRE_n/CLR_n act combinationally. Setup and hold windows are adjustable in clocks (`setup_win`, `hold_win`); on a violation, the policy determines the result (hold, 0, 1, random). If PRE_n and CLR_n are released together, CLR wins deterministically.

With window 0/0, the behavioral model takes a change of D in the clock of the edge immediately, while the gate model keeps the old value for D = 1→0. With setup window 2 and policy "hold", both agree. `MISM_CNT` counts mismatches, once per event, even if the gate is briefly restless afterwards.

## Chain FF1 → FF2

`chain = 1` connects FF2.D to Q1 and FF2.CP to CP1. Q2 follows Q1 one edge later: the classic 2-FF synchronizer built from two halves of the same chip.

## Lessons from running on the board

- **Races via AXI:** if D1 and CP1 are set in **one** write, they reach the gate in the same clock, and the gate oscillates. The backend therefore writes several pins one at a time (PRE/CLR, then D, CP last); the "Rennen" (race) button in the dashboard does it in one write on purpose.
- **`struct.pack_into` writes zeros first:** when packing, CPython first fills the target area with 0 and then writes byte by byte. Via `/dev/mem`, PINS was therefore 0 for ~2 µs, i.e. PRE_n = CLR_n = 0 on both flip-flops. The event log showed it with a timestamp (207 clocks). Since then, `common/py/fpga_common.DevMemRegFile` accesses registers through a 32-bit `memoryview`.
- **soft_reset as CLR:** a hard reset of the gate registers while CP = 1 is applied would itself be a race. `soft_reset` therefore pulls CLR_n low on both flip-flops for 8 · n clocks (n = gate delay); the gates settle cleanly to Q = 0.
- **No asynchronous flip-flops:** PRE_n and CLR_n are asynchronous to the *modeled* clock CP, but in the FPGA they are ordinary synchronous logic. The design has 0 FDCE/FDPE and 0 latches; otherwise `build.tcl` aborts.
