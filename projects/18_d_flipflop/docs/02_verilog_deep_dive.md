# 18_d_flipflop — Verilog Deep Dive & AXI4-Lite Register-Map

## Modul-Hierarchie

| Datei | Inhalt |
| :--- | :--- |
| `rtl/d_flipflop_core.v` | Kern: 4 Modi, Flankenerkennung, Setup/Hold-Modell, Policy, Prellgenerator, Zähler |
| `rtl/evt_detect.v` | erkennt Änderungen des 16-Bit-Statusworts für den Event-Log |
| `../common/rtl/evt_log.v` | FIFO 64 × 64 Bit im LUTRAM (`20x RAM64M`), 32-Bit-Zeitstempel, Overflow, Drop-Zähler |
| `rtl/axi_d_flipflop.v` | AXI4-Lite-Slave an `0x43C00000`, W1P-Impulse, `USR_ACCESSE2` |
| `rtl/version.vh` | `D_FLIPFLOP_HW_VERSION` / `PROJ_HW_VERSION` = `0x1802_0000`, erzeugt von `common/scripts/bump_version.sh` |

## Aufbau des Kerns

Der Kern hat drei Prozesse mit klar getrennten Aufgaben:

1. **`q_fdce`** — `always @(posedge clk or posedge clr_r)`: das einzige Flipflop mit asynchronem Reset. `clr_r` kommt selbst aus einem Register (`clr_r <= use_fdce && rst_eff`), ist also glitchfrei. Vivado setzt genau dieses FF als **FDCE** um.
2. **Synchroner Hauptprozess** — `q_fdre`, Master, Slave, Flankenalter, Hold-Fenster, Prellgenerator, Flags. Reset über `rst_n` oder `soft_reset`.
3. **Synchronisierer, LFSR, Zähler** — nur `rst_n`. Dieser Block läuft auch während eines async Clear weiter, sonst würde der Clear seinen eigenen Synchronisierer festhalten.

Beide Q-Flipflops laden in jedem Takt dasselbe `q_nxt`. Der Ausgang wählt: `q = use_fdce ? q_fdce : q_fdre` mit `use_fdce = (mode == 3) && async_rst_sel`. Beim Umschalten springt Q deshalb nicht.

### Wichtige Signale

```verilog
wire clk_edge    = step_clk || (en_cdc && !en_prev);           // steigende Flanke oder Step
wire edge_active = clk_edge && ((mode == 2'd1) || (ce_en && mode[1]));
wire viol_su = edge_active && (setup_win != 0) && (age_now < setup_win);
wire viol_ho = hold_armed && d_chg && (clk_age <= hold_win);
```

- `d_age` zählt die Takte seit der letzten Änderung von `d_eff`, `clk_age` die Takte seit der letzten aktiven Flanke (beide sättigen bei 255).
- `hold_armed` öffnet das Hold-Fenster an einer aktiven Flanke ohne Setup-Verletzung und schließt es nach der ersten Hold-Verletzung oder nach `hold_win` Takten. So gibt es höchstens eine Verletzung pro Flanke.

### Stimulus-Generator

Im synchronen Hauptprozess läuft eine Zustandsmaschine (`st_state`: 0 idle, 1 PRE, 2 RUN). Während sie aktiv ist, ersetzen ihre Register `st_dv` und `st_clk` die Ausgänge des Synchronisierers:

```verilog
wire d_cdc  = stim_act ? st_dv  : d_sync[1];
wire en_cdc = stim_act ? st_clk : en_sync[1];
```

Beide Signale kommen aus Registern im selben Takt, der Abstand zwischen D-Wechsel und Flanke stimmt deshalb auf 10 ns genau. `viol_su` und `viol_ho` werden während RUN in `stim_su`/`stim_ho` festgehalten, am Ende wird Q nach `stim_q` übernommen. Der Stimulus belegt etwa 50 Flipflops (vier 9-Bit-Zähler, D/CLK, Ergebnis-Flags).

### Nächster Q-Wert

| Modus | `q_nxt` |
| :---: | :--- |
| 0 | `d_eff`, solange EN=1 (oder Prellen aktiv und kein Stimulus), sonst `q` |
| 1 | an `clk_edge`: `master_q` (bei Setup-Verletzung `viol_val`) |
| 2 / 3 | an `clk_edge` mit RST und FDRE-Pfad: `0`; an aktiver Flanke: `d_eff` (bei Setup-Verletzung `viol_val`) |
| 1–3 | bei Hold-Verletzung zusätzlich: `viol_val` |

## Register-Map (`0x43C00000`)

| Offset | Register | Zugriff | Inhalt |
| :--- | :--- | :---: | :--- |
| `0x00` | `REG_CTRL` | R/W | `[1:0]` mode, `[3:2]` viol_policy, `[4]` async_rst_sel, `[5]` ce_en; W1P: `[6]` soft_reset, `[7]` clear_cnt, `[8]` step_clk, `[9]` bounce_trig |
| `0x04` | `REG_INPUTS` | R/W | `[0]` D, `[1]` EN/CLK, `[2]` RST, `[3]` bounce_target (0 = D, 1 = RST), `[7:4]` setup_win, `[11:8]` hold_win |
| `0x08` | `REG_STATUS` | R | `[0]` Q, `[1]` /Q, `[3:2]` mode, `[4]` master_q, `[5]` slave_q, `[6]` changed, `[7]` viol_flag, `[8]` cdc_flag (beide sticky bis `clear_cnt`), `[9]` viol_tgl, `[10]` cdc_tgl (kippen pro Ereignis, ab `0x18030000`); `[31:16]` event_seq |
| `0x0C` | `REG_VIOL_CNT` | R | Setup-/Hold-Verletzungen |
| `0x10` | `REG_CDC_CNT` | R | Eingangswechsel am Synchronisierer |
| `0x14` | `REG_CHANGE_CNT` | R | Wechsel von Q, auch durch den async Clear |
| `0x18` | `REG_VERSION` | R | `0x18050000` |
| `0x1C` | `REG_BUILD_TS` | R | `USR_ACCESSE2`: Zeitstempel des Bitstreams |
| `0x20` | `EVT_STATUS` | R | `[6:0]` Füllstand (0–64), `[15]` overflow, `[31:16]` dropped (Ausgang `status_word` von `common/rtl/evt_log.v`) |
| `0x24` | `EVT_TS` | R | Zeitstempel des ältesten Eintrags |
| `0x28` | `EVT_DATA` | R | `[15:0]` Statuswort, `[31:16]` event_seq des ältesten Eintrags |
| `0x2C` | `EVT_CTRL` | W1P | `[0]` POP, `[1]` FIFO, overflow und dropped löschen |
| `0x30` | `TIME_NOW` | R | freilaufender 32-Bit-Zähler, 100 MHz |
| `0x34` | `REG_STIM` | R/W | `[7:0]` offset (−128…+127, t_D − t_Flanke), `[8]` D-Zielwert; W1P `[9]` arm |
| `0x38` | `REG_STIM_RES` | R | `[0]` done, `[1]` busy, `[2]` Setup-Verletzung, `[3]` Hold-Verletzung, `[4]` Q am Ende, `[15:8]` offset |

`EVT_STATUS` kommt seit `0x18040000` direkt aus `common/rtl/evt_log.v` (`status_word`) und hat damit dasselbe Layout wie Projekt 17. Bis `0x18030000` lag `overflow` hier auf Bit 8; das Backend dekodiert abhängig von der HW-Version (`decode_evt_status()` in `common/py/fpga_common.py`). `overflow` und `dropped` bleiben stehen, bis `EVT_CTRL[1]` das Log löscht.

## Tests

`scripts/sim.sh` führt beide Testbenches aus und verlangt jeweils `Summary: N/N passed (failed=0)`.

- `tb/tb_d_flipflop.v` (43 Checks, direkt am Kern): Reset; Latch transparent/haltend, Prellen; Modus 2 nur an der Flanke, kein Latch bei CLK=1, sync R auch bei CE=0; Master-Slave mit Single-Step; Setup/Hold (keine Verletzung ohne Flanke, genau eine pro Flanke, Policy 0 und 2); Modus 3 async Clear ohne Hänger, Zähler bleiben erhalten; sync Reset; Event-Log; Stimulus-Sweep −8…+8 mit exakten Fenstergrenzen, CE=0, Modus 1 und Modus 0; Toggle-Bits: 7 Verletzungen im Sweep ergeben genau 7 Events mit gekipptem `viol_tgl`, `clear_cnt` und Soft-Reset lassen die Bits stehen, 3 D-Wechsel ergeben 3 CDC-Events; Stimulus-Vorrang: Prellen auf D über die Flanke ändert das Sweep-Ergebnis nicht (B1), Prellen auf RST löst keinen Reset aus (B2), ohne Stimulus wirkt das Prellen wieder (B3).
- `tb/tb_axi_d_flipflop.v` (118 Checks inkl. Antwort-Checks pro Zugriff, über AXI4-Lite): Handshake, Versionsregister (Byte `0x18`), Modus 2 mit Step, `STATUS[10]` kippt bei D-Wechsel, Modus 3 async Clear, Event-FIFO mit POP, FIFO-Überlauf nach 80 D-Wechseln (`EVT_STATUS` count 64, Bit 15, dropped > 0, `clr_log` setzt zurück), `REG_STIM`/`REG_STIM_RES` (Setup-Verletzung bei −2, keine bei +6, Rücklesen).
