<!-- source: ../02_verilog_deep_dive.md sha256:e9a92d3394842c31 -->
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

## ttl_7474_core

| Part | Function |
| :--- | :--- |
| `pin_s1/pin_s2` | 2-FF synchronizer (`ASYNC_REG`) for all 8 pins. All pins have the same latency, simultaneous changes stay simultaneous |
| `rng` | xorshift64, 64 new bits per clock. 4 × 12 bits give each gate a skipped step with p = 2^−(jit_p+1); bit 63/62 is the random value for policy 3 |
| `step_cnt` | `step_clk` generates a CP1 pulse of 8 clocks |
| `sr_cnt` | `soft_reset` pulls CLR_n low on both FFs for 8 clocks (instead of forcing the gates) |
| Stimulus | as in 18: 32 clocks lead-in with D = /target, then D change and CP edge at distance `offset`, 64 clocks run-out. Result: Q of both models, `osc` (gate not settled at the end), number of restless steps |
| `unst1/2` | counts gate steps without settling. On settling → `settle_last`/`settle_max`; from 256 → `osc1/2` |
| `m1_s/m2_s` | last comparison gate ↔ behavior while settled. It stays valid during restlessness, so a mismatch counts once |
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
| `0x00` | CTRL | R/W | `[1:0]` policy, `[2]` chain, `[3]` jit_en, `[5:4]` jit_p, `[6]` gate_run (reset 1); W1P `[8]` soft_reset, `[9]` clear_cnt, `[10]` step_clk, `[11]` gate_step |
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

All accesses as one 32-bit word. Writing PINS byte by byte or via `struct.pack_into` creates intermediate values, and the gate model reacts to them like a real chip.

## Tests

`scripts/sim.sh` runs three testbenches and requires `Summary: N/N passed (failed=0)` from each.

- `tb/tb_ttl7474_nand.v` (29 checks, gate model only): idle state; t_PLH = 2, t_PHL = 3; lock-out of D changes while CP = 1; no /Q glitch (A6); PRE/CLR alone, both, "the last one released wins", simultaneous release oscillates; setup/hold limits for 0→1 and 1→0; jitter resolves races (50 attempts); freezing with `step = 0`.
- `tb/tb_ttl_7474.v` (31 checks, core): both models against each other, PRE/CLR, edge during CLR, oscillation without mismatch, chain, stimulus (race, mismatch counted once, setup window with policy, hold), jitter, single step, `clear_cnt`, `soft_reset` without a phantom edge.
- `tb/tb_axi_ttl_7474.v` (24 checks, via AXI4-Lite): version, reset values, D/CP separately vs. in one access, `soft_reset`, chain with `step_clk`, freezing and single steps, STIM/STIM_RES, byte strobes, counters, event log with POP, overflow and `clr_log`.

Counter-tests: removing a connection in the gate model (G2 to G1, G4 to G3) or swapping `G_INIT` makes exactly the matching checks fail. The old mismatch counting fails in C3 and X9.
