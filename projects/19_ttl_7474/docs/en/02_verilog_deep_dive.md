<!-- source: ../02_verilog_deep_dive.md sha256:486ce6b306b0f69e -->
# 19_ttl_7474 — Verilog deep dive & AXI4-Lite register map

*Deutsche Fassung: [../02_verilog_deep_dive.md](../02_verilog_deep_dive.md)*

## Module hierarchy

~~~
axi_ttl_7474            AXI4-Lite slave, registers, W1P pulses, USR_ACCESSE2
├── ttl_7474_core       synchronizer, stimulus, jitter, comparison, status word
│   ├── ttl7474_nand ×2 6 NAND3 as registers (FF1, FF2)
│   └── ttl7474_beh  ×2 behavioral model with setup/hold window (FF1, FF2)
├── evt_detect          writes an event on every change of the status word
└── evt_log             common/rtl: 64 entries, timestamp, overflow
~~~

## ttl7474_nand — gates as registers

~~~verilog
assign g_nxt[0] = ~(pre_n & g[3] & g[1]);   // G1
assign g_nxt[1] = ~(g[0]  & clr_n & cp);    // G2
assign g_nxt[2] = ~(g[1]  & cp & g[3]);     // G3
assign g_nxt[3] = ~(g[2]  & clr_n & d);     // G4
assign g_nxt[4] = ~(pre_n & g[1] & g[5]);   // G5 = Q
assign g_nxt[5] = ~(g[4]  & g[2] & clr_n);  // G6 = /Q
assign stable   = (g_nxt == g);
~~~

In every clock each gate takes `g_nxt`, unless `hold[i]` is set (jitter) or `step = 0` (frozen). There is no combinational loop: all feedback runs through the registers `g`. `stable` means that no gate would change in the next step. The idle state after reset is `G_INIT = 6'b10_1110` (Q = 0 with CP = 0, D = 0).

### Gate delay (from `0x1902`)

~~~verilog
wire [3:0]  n    = (dly == 4'd0) ? 4'd1 : dly;
wire [13:0] mask = (14'd1 << (n - 4'd1)) - 14'd1;   // die n-1 juengsten Stufen
// je Gatter gi:
reg  [13:0] dl;    // Transport: Werte unterwegs, [0] = juengster
reg  [3:0]  cnt;   // Traegheit: Schritte in Folge mit g_nxt != g
wire        tap = (n == 4'd1) ? g_nxt[gi] : dl[n - 4'd2];
assign pend[gi] = !inert && |((dl ^ {14{g[gi]}}) & mask);
~~~

- **Transport:** `dl` shifts in `g_nxt`, and the gate takes the tap `dl[n-2]`. At n = 1 this is `g_nxt` directly, i.e. exactly the old model.
- **Inertial:** `cnt` counts how many steps `g_nxt` has differed from `g` without interruption. At n the gate takes the new value; any return resets `cnt` to 0.
- **`stable`** now means `g_nxt == g` **and** nothing in flight: with transport, the n − 1 youngest stages of `dl` must not hold a value that differs from the output (`pend`). Without this mask the model would report rest while a pulse is still in the line.
- **`cfg_chg`:** when n or the model changes, `dl` and `cnt` are set to the current output. Otherwise old values would come out of the line as a phantom pulse.

### Delay per gate and edge (from `0x1903`)

~~~verilog
// je Gatter gi, registriert (wirkt einen Takt nach dem Schreiben):
wire [3:0] nr_in = gd_en ? {2'd0, gd[4*gi +: 2]} + 4'd1     : n_in;   // steigend
wire [3:0] nf_in = gd_en ? {2'd0, gd[4*gi + 2 +: 2]} + 4'd1 : n_in;   // fallend
wire       tap_r = (nr == 4'd1) ? g_nxt[gi] : dl[nr - 4'd2];
wire       tap_f = (nf == 4'd1) ? g_nxt[gi] : dl[nf - 4'd2];
// Transport:  g <= r_le_f ? (tap_r | tap_f) : (tap_r & tap_f);
// Traegheit:  Umschalten nach (g_nxt ? nr : nf) Schritten in Folge
~~~

- Without `gd_en`, `nr = nf = n` and both taps are equal: the `0x1902` model is kept bit for bit.
- **OR or AND:** if ↑ ≤ ↓, the output becomes 1 as soon as the tap after ↑ sees a 1, and becomes 0 only when the tap after ↓ also sees a 0. A 0 gap shorter than ↓ − ↑ does not get through. For ↑ > ↓ the same applies with AND for 1 pulses.
- `mask` covers the max(↑, ↓) − 1 youngest stages; `cfg_q` holds all 48 bits {nf, nr} of the previous clock for `cfg_chg`.
- `r_le_f`, `nr`, `nf` and `mask` are registers. Since `0x19020001` this also applies to the common delay and to `osc_lim` in the core; the mock models the one-clock delay.

## ttl_7474_core

| Part | Function |
| :--- | :--- |
| `pin_s1/pin_s2` | 2-FF synchronizer (`ASYNC_REG`) for all 8 pins. All pins have the same latency, simultaneous changes stay simultaneous |
| `rng` | xorshift64, 64 new bits per clock. 4 × 12 bits give each gate a skipped step with p = 2^−(jit_p+1); bit 63/62 is the random value for policy 3 |
| `step_cnt` | `step_clk` generates a CP1 pulse of 8 clocks |
| `gn` | effective gate delay n (`gate_dly`, 0 → 1); `st_settle`, `st_post` and `osc_lim` derive from it |
| `sr_cnt` | `soft_reset` pulls CLR_n low on both FFs for 8 · n clocks (instead of forcing the gates), 7 bits wide |
| Stimulus | as in 18: 16 + 16n clocks lead-in with D = /target, then D change and CP edge at distance `offset`, 48 + 16n clocks run-out (32 / 64 at n = 1). Result: Q of both models, `osc` (gate not settled at the end), number of restless steps |
| `unst1/2` | counts gate steps without settling. On settling → `settle_last`/`settle_max`; from `osc_lim` = 256 · n → `osc1/2` |
| `m1_s/m2_s` | last comparison gate ↔ behavior while settled. It stays valid during restlessness, so a mismatch counts once |
| `prof_*` | from `0x1904`, FF1 only and only in the measurement phase of the stimulus: `g1_chg = g1 ^ g1_q` (change against the previous clock) counts per gate up to 31 (`prof_tg`), keeps `st_t` of the last change in G1 … G4 (`prof_t_in`) and G5/G6 (`prof_t_out`) and counts restless steps with G2 = 0 (`prof_g2lo`); `stim_arm` and `soft_reset` clear everything |
| `q1s … q2ns` | Q and /Q of the gate, taken over only while settled. Otherwise the 50 MHz oscillation would flood the event FIFO |

### Status word (`STATUS[15:0]`, source of the event log)

| Bit | Name | Bit | Name |
| :---: | :--- | :---: | :--- |
| 0 | Q1 gate (settled) | 8 | osc1 |
| 1 | /Q1 gate (settled) | 9 | osc2 |
| 2 | Q2 gate (settled) | 10 | viol_flag |
| 3 | /Q2 gate (settled) | 11 | mism_flag |
| 4 | Q1 behavior | 12 | viol_tgl |
| 5 | Q2 behavior | 13 | mism_tgl |
| 6 | FF1 restless | 14 | chain |
| 7 | FF2 restless | 15 | stim_busy |

## Register map (`0x43C00000`)

| Offset | Name | Access | Content |
| :---: | :--- | :---: | :--- |
| `0x00` | CTRL | R/W | `[1:0]` policy, `[2]` chain, `[3]` jit_en, `[5:4]` jit_p, `[6]` gate_run (reset 1), `[7]` gate_inert, `[15:12]` gate_dly (from `0x1902`); W1P `[8]` soft_reset, `[9]` clear_cnt, `[10]` step_clk, `[11]` gate_step |
| `0x04` | PINS | R/W | `[7:0]` D1 CP1 PRE1_n CLR1_n D2 CP2 PRE2_n CLR2_n (reset `0xCC`), `[11:8]` setup_win, `[15:12]` hold_win |
| `0x08` | STATUS | R | `[15:0]` status word, `[31:16]` event_seq |
| `0x0C` | GATES | R | `[5:0]` G1–G6 FF1, `[13:8]` FF2, `[16]`/`[17]` settled, `[27:24]` effective D1 CP1 D2 CP2, `[31]` osc_flag |
| `0x10` | VIOL_CNT | R | setup/hold violations of the behavioral model |
| `0x14` | MISM_CNT | R | mismatches gate ↔ behavior |
| `0x18` | VERSION | R | `0x19MMPPPP` from `VERSION` |
| `0x1C` | BUILD_TS | R | `USR_ACCESSE2` |
| `0x20`–`0x30` | Event log | | standard from `common`: EVT_STATUS, TS, DATA, CTRL (W1P pop/clr), TIME_NOW |
| `0x34` | STIM | R/W | `[7:0]` offset (signed), `[8]` D target, W1P `[9]` arm |
| `0x38` | STIM_RES | R | `[0]` done `[1]` busy `[2]` setup `[3]` hold `[4]` Q behavior `[5]` Q gate `[6]` osc, `[15:8]` offset, `[31:16]` restless steps |
| `0x3C` | SETTLE | R | `[15:0]` last, `[31:16]` longest restlessness FF1 (gate steps) |
| `0x40` | GDLY | R/W | from `0x1903`: `[31]` per-gate delay on; per gate k = 0 … 5 (G1 … G6) `[4k+1:4k]` rising − 1, `[4k+3:4k+2]` falling − 1; applies to FF1 and FF2, byte strobes per byte |

| `0x44` | PROF_TG | R | from `0x1904`: changes per gate FF1 in the last stimulus, `[5k+4:5k]` for G(k+1), stops at 31 |
| `0x48` | PROF_T | R | `[8:0]` clock of the last change in G1 … G4, `[24:16]` in G5/G6 (counted from the start of the measurement phase; CP edge at `max(0, −offset)`) |
| `0x4C` | PROF_LO | R | `[15:0]` restless steps with G2 = 0 |

From `0x1903` the address bus is 7 bits wide (`C_S_AXI_ADDR_WIDTH = 7`). Older HW sees only 6 bits, so an access to `0x40` lands on CTRL there; the backend therefore accesses GDLY only from `0x19030000`.

All accesses as one 32-bit word. Writing PINS byte by byte or via `struct.pack_into` creates intermediate values, and the gate model reacts to them like a real chip.

## Tests

`scripts/sim.sh` runs three testbenches and requires `Summary: N/N passed (failed=0)` from each.

- `tb/tb_ttl7474_nand.v` (81 checks, gate model only): idle state; t_PLH = 2, t_PHL = 3; lock-out of D changes while CP = 1; no /Q glitch (A6); PRE/CLR alone, both, "the last one released wins", simultaneous release oscillates; setup/hold limits for 0→1 and 1→0; jitter resolves races (50 attempts); freezing with `step = 0`. Group F (delay 4): t_PLH = 2 × 4, t_PHL = 3 × 4 steps; a 2-step CP pulse catches the latch with transport (oscillates) and is swallowed with inertial delay; releasing PRE + CLR together oscillates even with inertial delay; race window −3 … +3 (transport) or only 0 (inertial); changing the delay at rest changes nothing. Group H (per gate, transport and inertial): all 1/1 = old model (t_PLH 2, t_PHL 3), all 2/2 = common delay 2 (4 / 6), G5 ↑3: t_PLH = 1 + 3, t_PHL stays 3, G5 ↓3: t_PHL = 2 + 3; with G2 ↓4 a 2-step CP pulse is swallowed, with 1/1 it switches Q.
- `tb/tb_ttl_7474.v` (49 checks, core): both models against each other, PRE/CLR, edge during CLR, oscillation without mismatch, chain, stimulus (race, mismatch counted once, setup window with policy, hold), jitter, single step, `clear_cnt`, `soft_reset` without a phantom edge. Group G (delay 4): `soft_reset` brings Q1 = 0 to rest, settling after CP1 takes 3 × 4 = 12 steps, edges of the race window via the stimulus (transport −4/−3/+3/+4, inertial −1/0/+1), `osc` only after the limit of 1024 (not after 600, but after 1100 steps). Group P (unrest profile): clean D → 1 with one change each in G1 G2 G4 G5 G6, input latch settled 2 and output 4 clocks after the edge, 2 steps with G2 = 0; D → 0 without a change in G2; a race without jitter saturates all counters at 31; `stim_arm` clears; at delay 4 the output follows the input by 2 × 4 clocks.
- `tb/tb_axi_ttl_7474.v` (38 checks, via AXI4-Lite): version, reset values, D/CP separately vs. in one access, `soft_reset`, chain with `step_clk`, freezing and single steps, STIM/STIM_RES, byte strobes, counters, event log with POP, overflow and `clr_log`. X14: read back CTRL `[7]` and `[15:12]`; a write to byte 0 only leaves `gate_dly` unchanged. X15: stimulus via AXI at delay 4 with transport and inertial delay, then back to delay 0 (= 1). X16: GDLY 0 after reset, read-back, byte 3 writes only the enable bit, `0x44` reads 0 after `soft_reset` (unused up to `0x1903`, PROF_TG from `0x1904`). X17: stimulus with G5 ↑3. X18: PROF_TG, PROF_T and PROF_LO after this stimulus (output settled only 4 clocks after the input because of G5 ↑3).

For `0x1904` the profile was also compared in the core: 12 × 60 stimuli with random configuration without jitter, RTL and mock equal bit for bit. For `0x1903` an RTL ↔ mock comparison was run: 5 × 4000 clocks with random inputs, jitter and changing configuration, gate values and `stable` equal clock by clock.

Counter-tests: removing a connection in the gate model (G2 to G1, G4 to G3) or swapping `G_INIT` makes exactly the matching checks fail. The old mismatch counting fails in C3 and X9.

## Timing

With the configurable delay, the setup slack dropped from +2.467 ns to **+0.412 ns**. The critical path runs through 11 logic levels from `gate_dly_r` via n, `mask` and `osc_lim` to `pend`/`stable`, the compare in `unst`, the status word and the CE of `wr_data` in `evt_detect`. All values at the start of the path change only on a CTRL write. From `0x19020001` on, `n`, `mask` and `osc_lim` are therefore registers: WNS **+1.364 ns**. With per-gate delays (`0x1903`) WNS is **+1.676 ns**; the additional taps are not on the critical path. With the unrest profile (`0x1904`) it is **+1.387 ns**.
