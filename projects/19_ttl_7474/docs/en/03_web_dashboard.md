<!-- source: ../03_web_dashboard.md sha256:28b244918153300d -->
# 19_ttl_7474 — Web dashboard & REST API

*Deutsche Fassung: [../03_web_dashboard.md](../03_web_dashboard.md)*

## Architecture

- **Backend `sw/ttl_7474_web.py`:** register access via `common/py/fpga_common.DevMemRegFile` (`0x43C00000`, always 32 bit), HTTP via `common/py/web_base.py`. An `EventPoller` drains the hardware event log every 25 ms; after `soft_reset` its time base restarts (`reset_time()`), because the log's time counter is tied to the soft reset.
- **Mock `sw/ttl7474_sim.py`:** not a rough imitation as in 18, but a **cycle-accurate Python model** of the same register map (gates, behavioral model, synchronizer, xorshift64 with the same seed, stimulus, `evt_detect`, `evt_log`). Every register access lets 300 clocks pass. `test_sw.sh` runs the unchanged `hw_smoke.py` against this model; setup/hold table and metastability statistics match the board (at p = 1/16: τ = 8.08 in the model, 8.09 on the board, 2 unresolved cases in both).
- **Frontend `sw/web_ui/index.html`:** a single page, polling every 400 ms.

The dashboard itself is in German; the screenshots below show the original UI.

## Page layout

| Area | Content |
| :--- | :--- |
| top left | 6-NAND schematic for FF1 or FF2: inputs with level, net name and value at every gate input (`G4=0`), outputs Q/Q̄. **Gates outlined in orange switch in the next step** (computed from the same equations as `ttl7474_nand.v`). Below: Q of the behavioral model and the state settled / restless / oscillating. "Gatter eingefroren" (gates frozen) plus "1 Schritt" / "3 Schritte" (1 / 3 steps) shows the propagation step by step |
| top right | 8 pin switches, CP1 pulse, "Rennen: D1 + CP1 zugleich" (race: D1 + CP1 at once), "PRE + CLR los" (release PRE + CLR), chain, jitter with p, delay (1 … 15 steps) and "Trägheit" (inertial; both trigger soft_reset, the delay sets the sweep to −4n … +3n), policy, setup/hold window, soft_reset. Below it, from HW `0x1903`, "je Gatter" (per gate) with ↑/↓ for G1 … G6 (1 … 4 steps each; every change switches the per-gate delay on and triggers soft_reset, sweep −16 … +12). While "je Gatter" is off, the selects are dimmed: they show the stored values, which only take effect when it is switched on. "alle 1/1" (all 1/1) resets all gates without switching "je Gatter" on or off. Function table of the 74x74 with the active row highlighted, 8 key figures |
| bottom left | Stimulus sweep: per offset new / old / oscillates (with ×8/×32 share "new" in %), second row behavioral model. Metastability: 200/1000/3000 races, histogram of restless steps with logarithmic axis and dashed τ fit line (fit from k = 5n, from delay 2 on also τ in gate delays). The measurement runs in the middle of the race window from the last sweep D → 1; without an oscillating offset at the default offset. From HW `0x1904` the unrest profile follows below: mean changes per gate, when the input and output latches settle, and P(Q = 1) if G2 was mostly 0 during the unrest |
| bottom right | Event log: Q1/Q2 per gate and behavior, flags B (restless), O (oscillates), M (mismatch), S (setup/hold), status word. From SW 0.4.2 the log pauses during metastability runs and sweeps: a run produces about 16 events per race, and the 64-entry FIFO used to overflow at once. Afterwards a line like "Meta 1000 Rennen: 15751 Events nicht protokolliert" (events not logged) appears; a single stimulus is still logged |

## Screenshots (live, HW `0x19040000`, SW `v0.4.2`)

### 01 — Idle state

![Idle state](../images/01_19_ttl_7474.png)

After soft_reset: G1…G6 = 0 1 1 1 0 1, Q = 0 in both models, no gate active.

### 02 — D1, then CP1

![Edge with D=1](../images/02_19_ttl_7474.png)

D1 and CP1 in two accesses: G2 has fallen and holds G5 = Q at 1. Last restlessness = 3 steps.

### 03 — Single step after the edge

![Single step](../images/03_19_ttl_7474.png)

Gates frozen, D1 = 1, CP1 = 1, one step: G2 is already 0, Q still 0. Orange: G5 switches in the next step.

### 04 — Race

![Race](../images/04_19_ttl_7474.png)

D1 and CP1 in one write access: the output latch oscillates, `osc_flag` = 1. The function table nevertheless shows "edge takes D = 1"; the table knows no time.

### 05 — Stimulus sweep

![Sweep](../images/05_19_ttl_7474.png)

D → 1, offset −4…+3: `NNNNXAAA`. Setup 1 step, hold 0, at offset 0 the gate oscillates. The behavioral model (window 0/0) already takes the new value at offset 0.

### 06 — Metastability

![Metastability](../images/06_19_ttl_7474.png)

Jitter p = 1/4, 1000 races: P(Q = 1) ≈ 0.67, τ ≈ 2 steps. From k = 5 on, the bars lie on a straight line on the logarithmic axis: exponential decay.

### 07 — Chain FF1 → FF2

![Chain](../images/07_19_ttl_7474.png)

Two CP1 pulses with D1 = 1: Q1 = Q2 = 1, view FF2 with D = Q1 at the input.

### 08 — Delay 4 with inertial delay

![Delay 4, inertial](../images/08_19_ttl_7474.png)

Delay 4 steps, inertial delay on. Sweep D → 1 from −16 to +12: `N×16 X A×12`, only offset 0 oscillates (with transport it would be −3 … +3). Below, 1000 races with jitter p = 1/4: the histogram has two peaks; some races resolve after a few steps, the rest from about 20 steps on; τ is about one gate delay.

### 09 — G4 rising 1, falling 4: the race window moves

![G4 1/4](../images/09_19_ttl_7474.png)

Per-gate delay, only G4 falls in 4 steps instead of 1. Sweep D → 1 from −8 to +8: `N×5 X A×11`, the race window is now at −3 instead of 0 – the setup time has grown by 3 steps. The measurement below runs automatically at offset −3; P(Q = 1) is about 0.33 instead of 0.68.

### 10 — Unrest profile with a slow output latch

![Unrest profile, G5 3/3](../images/10_19_ttl_7474.png)

Per-gate delay, G5 rises and falls in 3 steps. 1000 races with p = 1/4 at offset 0. The profile line below the result shows that G3/G4 change most often and that the input latch settles after just over 5 clocks, as with 1/1; only the output settles about 4.5 clocks later. P(Q = 1) stays at about 0.67.

## REST endpoints (`http://192.168.50.2:8080`)

| Method | Path | Content |
| :---: | :--- | :--- |
| GET | `/api/status` | version, CTRL fields, `pins`, window, `status` (decoded), `g1`/`g2`, `stable1/2`, `eff`, counters, `settle_last/max`, `gate_dly`, `gate_inert`, `gate_n` (time base: delay, with per-gate delay 4), from `0x1903` `gate_gd_en` and `gate_gd` (6 pairs [↑, ↓]) |
| GET | `/api/events?since_id=N&limit=M` | events with `t_us`, `dt_us`, decoded status word, `overflow`, `dropped`; from SW 0.4.2, after `/api/meta` and `/api/sweep` one line with `note` and `suppressed` instead of the run's events |
| POST | `/api/ctrl` | `viol_policy`, `chain`, `jit_en`, `jit_p`, `gate_run`, `gate_dly` (0–15), `gate_inert`, from `0x1903` `gate_gd_en` and `gate_gd` (6 pairs [↑, ↓], 1–4 each; otherwise 400); `soft_reset`, `clear_cnt`, `step_clk`, `gate_steps` (1–64), `clear_events` |
| POST | `/api/pins` | `d1` … `clr2_n`, `setup_win`, `hold_win`. Several pins one at a time in the order PRE/CLR → D → CP; `together: 1` writes them in one access |
| POST | `/api/stim` | `offset`, `d`, `prep` (default 1: Q1 = 1 − d beforehand) → `gate` (`new`/`old`/`osc`), `beh`, `setup`, `hold`, `settle`, from `0x1904` `prof` (`tg` per gate, `t_in`/`t_out` in clocks after the CP edge, `g2lo`; `profile: 0` omits it, sweeps do not read it) |
| POST | `/api/sweep` | `from`, `to` (−64…64), `d`, `repeat` (1–64, at most 4096 runs) → per offset `new`, `old`, `osc`, `beh_new`, `setup_n`, `hold_n`, `settle_mean/max` |
| POST | `/api/meta` | `runs` (10–5000), `d`, `offset` → `p_q1`, `unresolved`, `hist`, `gate_n`, `gate_inert`, `window_steps`, `fit` (`tau_steps`, `tau_ns`, `tau_gates` = τ / n, `null` with per-gate delay), `gate_gd_en`, `gate_gd`. Fit from k = 5n or 5 × mean per-gate delay. From `0x1904` `profile` over all resolved races: `tg_mean`, `t_in_mean`, `dt_out_mean/min/max`, `g2lo_hi`/`g2lo_lo` (`n`, `p_q1`). The stimulus first sets Q1 at offset −4n |
