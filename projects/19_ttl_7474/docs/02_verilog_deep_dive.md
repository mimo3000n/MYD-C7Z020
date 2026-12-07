# 19_ttl_7474 — Verilog Deep Dive & AXI4-Lite Register-Map

*English version: [en/02_verilog_deep_dive.md](en/02_verilog_deep_dive.md)*

## Modul-Hierarchie

~~~
axi_ttl_7474            AXI4-Lite-Slave, Register, W1P-Impulse, USR_ACCESSE2
├── ttl_7474_core       Synchronisierer, Stimulus, Jitter, Vergleich, Statuswort
│   ├── ttl7474_nand ×2 6 NAND3 als Register (FF1, FF2)
│   └── ttl7474_beh  ×2 Verhaltensmodell mit Setup/Hold-Fenster (FF1, FF2)
├── evt_detect          schreibt bei jeder Änderung des Statusworts ein Ereignis
└── evt_log             common/rtl: 64 Einträge, Zeitstempel, Überlauf
~~~

## ttl7474_nand — Gatter als Register

~~~verilog
assign g_nxt[0] = ~(pre_n & g[3] & g[1]);   // G1
assign g_nxt[1] = ~(g[0]  & clr_n & cp);    // G2
assign g_nxt[2] = ~(g[1]  & cp & g[3]);     // G3
assign g_nxt[3] = ~(g[2]  & clr_n & d);     // G4
assign g_nxt[4] = ~(pre_n & g[1] & g[5]);   // G5 = Q
assign g_nxt[5] = ~(g[4]  & g[2] & clr_n);  // G6 = /Q
assign stable   = (g_nxt == g);
~~~

Pro Takt übernimmt jedes Gatter `g_nxt`, außer `hold[i]` ist gesetzt (Jitter) oder `step = 0` (eingefroren). Es gibt keine kombinatorische Schleife: Die Rückkopplungen laufen alle über die Register `g`. `stable` heißt: Kein Gatter würde sich im nächsten Schritt ändern. Der Ruhezustand nach Reset ist `G_INIT = 6'b10_1110` (Q = 0 bei CP = 0, D = 0).

### Gatterlaufzeit (ab `0x1902`)

~~~verilog
wire [3:0]  n    = (dly == 4'd0) ? 4'd1 : dly;
wire [13:0] mask = (14'd1 << (n - 4'd1)) - 14'd1;   // die n-1 juengsten Stufen
// je Gatter gi:
reg  [13:0] dl;    // Transport: Werte unterwegs, [0] = juengster
reg  [3:0]  cnt;   // Traegheit: Schritte in Folge mit g_nxt != g
wire        tap = (n == 4'd1) ? g_nxt[gi] : dl[n - 4'd2];
assign pend[gi] = !inert && |((dl ^ {14{g[gi]}}) & mask);
~~~

- **Transport:** `dl` schiebt `g_nxt` ein, das Gatter übernimmt den Abgriff `dl[n-2]`. Bei n = 1 ist das direkt `g_nxt`, also genau das alte Modell.
- **Trägheit:** `cnt` zählt, wie viele Schritte `g_nxt` ununterbrochen von `g` abweicht. Bei n übernimmt das Gatter den neuen Wert; jede Rückkehr setzt `cnt` auf 0.
- **`stable`** heißt jetzt `g_nxt == g` **und** nichts unterwegs: Mit Transport darf in den n − 1 jüngsten Stufen von `dl` kein Wert stehen, der vom Ausgang abweicht (`pend`). Ohne diese Maske meldete das Modell Ruhe, während ein Puls noch in der Leitung steckt.
- **`cfg_chg`:** Ändert sich n oder das Modell, werden `dl` und `cnt` auf den aktuellen Ausgang gesetzt. Sonst kämen alte Werte aus der Leitung als Phantompuls heraus.

### Laufzeit je Gatter und Flanke (ab `0x1903`)

~~~verilog
// je Gatter gi, registriert (wirkt einen Takt nach dem Schreiben):
wire [3:0] nr_in = gd_en ? {2'd0, gd[4*gi +: 2]} + 4'd1     : n_in;   // steigend
wire [3:0] nf_in = gd_en ? {2'd0, gd[4*gi + 2 +: 2]} + 4'd1 : n_in;   // fallend
wire       tap_r = (nr == 4'd1) ? g_nxt[gi] : dl[nr - 4'd2];
wire       tap_f = (nf == 4'd1) ? g_nxt[gi] : dl[nf - 4'd2];
// Transport:  g <= r_le_f ? (tap_r | tap_f) : (tap_r & tap_f);
// Traegheit:  Umschalten nach (g_nxt ? nr : nf) Schritten in Folge
~~~

- Ohne `gd_en` ist `nr = nf = n`, und beide Abgriffe sind gleich: Das Modell von `0x1902` bleibt Bit für Bit erhalten.
- **ODER bzw. UND:** Ist ↑ ≤ ↓, wird der Ausgang 1, sobald der Abgriff nach ↑ eine 1 sieht, und erst 0, wenn auch der Abgriff nach ↓ eine 0 sieht. Eine 0-Lücke, die kürzer ist als ↓ − ↑, kommt nicht durch. Für ↑ > ↓ gilt dasselbe mit UND für 1-Pulse.
- `mask` deckt die max(↑, ↓) − 1 jüngsten Stufen ab, `cfg_q` hält alle 48 Bit {nf, nr} des vorigen Takts für `cfg_chg`.
- `r_le_f`, `nr`, `nf` und `mask` sind Register. Seit `0x19020001` gilt das auch für die gemeinsame Laufzeit und für `osc_lim` im Kern; das Mock bildet den einen Takt Verzögerung nach.

## ttl_7474_core

| Teil | Funktion |
| :--- | :--- |
| `pin_s1/pin_s2` | 2-FF-Synchronisierer (`ASYNC_REG`) für alle 8 Pins. Alle Pins haben dieselbe Latenz, gleichzeitige Änderungen bleiben gleichzeitig |
| `rng` | xorshift64, 64 neue Bits je Takt. 4 × 12 Bits ergeben je Gatter einen Aussetzer mit p = 2^−(jit_p+1); Bit 63/62 ist der Zufallswert für Policy 3 |
| `step_cnt` | `step_clk` erzeugt einen CP1-Puls von 8 Takten |
| `gn` | wirksame Gatterlaufzeit n (`gate_dly`, 0 → 1); daraus `st_settle`, `st_post`, `osc_lim` |
| `sr_cnt` | `soft_reset` zieht 8 · n Takte lang CLR_n an beiden FFs (statt die Gatter hart zu setzen), 7 Bit breit |
| Stimulus | wie in 18: 16 + 16n Takte Vorlauf mit D = /Ziel, dann D-Wechsel und CP-Flanke im Abstand `offset`, 48 + 16n Takte Nachlauf (bei n = 1: 32 / 64). Ergebnis: Q beider Modelle, `osc` (Gatter am Ende nicht in Ruhe), Zahl der unruhigen Schritte |
| `unst1/2` | zählt Gatterschritte ohne Ruhe. Beim Erreichen der Ruhe → `settle_last`/`settle_max`; ab `osc_lim` = 256 · n → `osc1/2` |
| `m1_s/m2_s` | letzter Vergleich Gatter ↔ Verhalten in Ruhe. Während Unruhe gilt er weiter, eine Abweichung zählt also einmal |
| `prof_*` | ab `0x1904`, nur FF1 und nur in der Messphase des Stimulus: `g1_chg = g1 ^ g1_q` (Wechsel gegenüber dem vorigen Takt) zählt je Gatter bis 31 (`prof_tg`), merkt `st_t` des letzten Wechsels in G1 … G4 (`prof_t_in`) und G5/G6 (`prof_t_out`) und zählt unruhige Schritte mit G2 = 0 (`prof_g2lo`); `stim_arm` und `soft_reset` setzen alles auf 0 |
| `q1s … q2ns` | Q und /Q des Gatters, nur in Ruhe übernommen. Sonst würde das Schwingen mit 50 MHz das Event-FIFO fluten |

### Statuswort (`STATUS[15:0]`, Quelle des Event-Logs)

| Bit | Name | Bit | Name |
| :---: | :--- | :---: | :--- |
| 0 | Q1 Gatter (in Ruhe) | 8 | osc1 |
| 1 | /Q1 Gatter (in Ruhe) | 9 | osc2 |
| 2 | Q2 Gatter (in Ruhe) | 10 | viol_flag |
| 3 | /Q2 Gatter (in Ruhe) | 11 | mism_flag |
| 4 | Q1 Verhalten | 12 | viol_tgl |
| 5 | Q2 Verhalten | 13 | mism_tgl |
| 6 | FF1 unruhig | 14 | chain |
| 7 | FF2 unruhig | 15 | stim_busy |

## Register-Map (`0x43C00000`)

| Offset | Name | Zugriff | Inhalt |
| :---: | :--- | :---: | :--- |
| `0x00` | CTRL | R/W | `[1:0]` Policy, `[2]` chain, `[3]` jit_en, `[5:4]` jit_p, `[6]` gate_run (Reset 1), `[7]` gate_inert, `[15:12]` gate_dly (ab `0x1902`); W1P `[8]` soft_reset, `[9]` clear_cnt, `[10]` step_clk, `[11]` gate_step |
| `0x04` | PINS | R/W | `[7:0]` D1 CP1 PRE1_n CLR1_n D2 CP2 PRE2_n CLR2_n (Reset `0xCC`), `[11:8]` setup_win, `[15:12]` hold_win |
| `0x08` | STATUS | R | `[15:0]` Statuswort, `[31:16]` event_seq |
| `0x0C` | GATES | R | `[5:0]` G1–G6 FF1, `[13:8]` FF2, `[16]`/`[17]` Ruhe, `[27:24]` wirksam D1 CP1 D2 CP2, `[31]` osc_flag |
| `0x10` | VIOL_CNT | R | Setup/Hold-Verletzungen des Verhaltensmodells |
| `0x14` | MISM_CNT | R | Abweichungen Gatter ↔ Verhalten |
| `0x18` | VERSION | R | `0x19MMPPPP` aus `VERSION` |
| `0x1C` | BUILD_TS | R | `USR_ACCESSE2` |
| `0x20`–`0x30` | Event-Log | | Standard aus `common`: EVT_STATUS, TS, DATA, CTRL (W1P pop/clr), TIME_NOW |
| `0x34` | STIM | R/W | `[7:0]` offset (signed), `[8]` D-Ziel, W1P `[9]` arm |
| `0x38` | STIM_RES | R | `[0]` done `[1]` busy `[2]` setup `[3]` hold `[4]` Q Verhalten `[5]` Q Gatter `[6]` osc, `[15:8]` offset, `[31:16]` unruhige Schritte |
| `0x3C` | SETTLE | R | `[15:0]` letzte, `[31:16]` längste Unruhe FF1 (Gatterschritte) |
| `0x40` | GDLY | R/W | ab `0x1903`: `[31]` Laufzeit je Gatter an; je Gatter k = 0 … 5 (G1 … G6) `[4k+1:4k]` steigend − 1, `[4k+3:4k+2]` fallend − 1; gilt für FF1 und FF2, Byte-Strobes je Byte |

| `0x44` | PROF_TG | R | ab `0x1904`: Wechsel je Gatter FF1 im letzten Stimulus, `[5k+4:5k]` für G(k+1), bleibt bei 31 stehen |
| `0x48` | PROF_T | R | `[8:0]` Takt des letzten Wechsels in G1 … G4, `[24:16]` in G5/G6 (gezählt ab Beginn der Messphase; CP-Flanke bei `max(0, −offset)`) |
| `0x4C` | PROF_LO | R | `[15:0]` unruhige Schritte mit G2 = 0 |

Ab `0x1903` ist der Adressbus 7 Bit breit (`C_S_AXI_ADDR_WIDTH = 7`). Ältere HW sieht nur 6 Bit, dort landet ein Zugriff auf `0x40` auf CTRL; das Backend greift deshalb erst ab `0x19030000` auf GDLY zu.

Alle Zugriffe als ein 32-Bit-Wort. Wer PINS byteweise oder über `struct.pack_into` schreibt, erzeugt Zwischenwerte, und das Gattermodell reagiert darauf wie ein echter Chip.

## Tests

`scripts/sim.sh` führt drei Testbenches aus und verlangt jeweils `Summary: N/N passed (failed=0)`.

- `tb/tb_ttl7474_nand.v` (81 Prüfungen, nur das Gattermodell): Ruhezustand; t_PLH = 2, t_PHL = 3; Sperre gegen D-Wechsel bei CP = 1; kein /Q-Glitch (A6); PRE/CLR einzeln, beide, „wer zuletzt losgelassen wird, gewinnt“, gleichzeitiges Loslassen schwingt; Setup/Hold-Grenzen für 0→1 und 1→0; Jitter löst Rennen auf (50 Versuche); Einfrieren mit `step = 0`. Gruppe F (Laufzeit 4): t_PLH = 2 × 4, t_PHL = 3 × 4 Schritte; ein CP-Puls von 2 Schritten fängt mit Transport den Latch (schwingt) und wird mit Trägheit verschluckt; PRE + CLR gleichzeitig los schwingt auch mit Trägheit; Rennfenster −3 … +3 (Transport) bzw. nur 0 (Trägheit); Wechsel der Laufzeit in Ruhe ändert nichts. Gruppe H (je Gatter, Transport und Trägheit): alle 1/1 = altes Modell (t_PLH 2, t_PHL 3), alle 2/2 = gemeinsame Laufzeit 2 (4 / 6), G5 ↑3: t_PLH = 1 + 3, t_PHL bleibt 3, G5 ↓3: t_PHL = 2 + 3; mit G2 ↓4 wird ein CP-Puls von 2 Schritten verschluckt, mit 1/1 schaltet er Q.
- `tb/tb_ttl_7474.v` (49 Prüfungen, Kern): beide Modelle gegeneinander, PRE/CLR, Flanke während CLR, Schwingen ohne Abweichung, Kette, Stimulus (Rennen, Abweichung einmal gezählt, Setup-Fenster mit Policy, Hold), Jitter, Einzelschritt, `clear_cnt`, `soft_reset` ohne Phantomflanke. Gruppe G (Laufzeit 4): `soft_reset` bringt Q1 = 0 in Ruhe, Einschwingen nach CP1 3 × 4 = 12 Schritte, Ränder des Rennfensters über den Stimulus (Transport −4/−3/+3/+4, Trägheit −1/0/+1), `osc` erst nach der Grenze 1024 (nicht nach 600, aber nach 1100 Schritten). Gruppe P (Unruhe-Profil): sauberes D → 1 mit je einem Wechsel in G1 G2 G4 G5 G6, Eingangslatch 2 und Ausgang 4 Takte nach der Flanke ruhig, 2 Schritte mit G2 = 0; D → 0 ohne Wechsel in G2; Rennen ohne Jitter sättigt alle Zähler bei 31; `stim_arm` setzt zurück; bei Laufzeit 4 liegt der Ausgang 2 × 4 Takte nach dem Eingang.
- `tb/tb_axi_ttl_7474.v` (38 Prüfungen, über AXI4-Lite): Version, Reset-Werte, D/CP einzeln vs. in einem Zugriff, `soft_reset`, Kette mit `step_clk`, Einfrieren und Einzelschritte, STIM/STIM_RES, Byte-Strobes, Zähler, Event-Log mit POP, Überlauf und `clr_log`. X14: CTRL `[7]` und `[15:12]` zurücklesen, ein Schreibzugriff nur auf Byte 0 lässt `gate_dly` stehen. X15: Stimulus über AXI bei Laufzeit 4 mit Transport und Trägheit, danach zurück auf Laufzeit 0 (= 1). X16: GDLY nach Reset 0, Rücklesen, Byte 3 schreibt nur das Freigabebit, `0x44` liest nach `soft_reset` 0 (bis `0x1903` unbelegt, ab `0x1904` PROF_TG). X17: Stimulus mit G5 ↑3. X18: PROF_TG, PROF_T und PROF_LO nach diesem Stimulus (Ausgang wegen G5 ↑3 erst 4 Takte nach dem Eingang ruhig).

Für `0x1904` lief zusätzlich ein Abgleich des Profils im Kern: 12 × 60 Stimuli mit zufälliger Konfiguration ohne Jitter, RTL und Mock Bit für Bit gleich. Für `0x1903` lief ein Abgleich RTL ↔ Mock: 5 × 4000 Takte mit zufälligen Eingängen, Jitter und wechselnder Konfiguration, Gatterwerte und `stable` Takt für Takt gleich.

Gegenproben: Wird im Gattermodell eine Leitung entfernt (G2 an G1, G4 an G3) oder `G_INIT` vertauscht, fallen gezielt die passenden Prüfungen. Die alte Abweichungszählung fällt in C3 und X9.

## Timing

Mit der einstellbaren Laufzeit sank der Setup-Slack von +2,467 ns auf **+0,412 ns**. Der kritische Pfad läuft über 11 Logikstufen von `gate_dly_r` über n, `mask` und `osc_lim` zu `pend`/`stable`, dem Vergleich in `unst`, dem Statuswort und dem CE von `wr_data` in `evt_detect`. Alle Werte am Anfang des Pfads ändern sich nur bei einem CTRL-Schreibzugriff. Ab `0x19020001` sind `n`, `mask` und `osc_lim` deshalb Register: WNS **+1,364 ns**. Mit den Laufzeiten je Gatter (`0x1903`) liegt WNS bei **+1,676 ns**; die zusätzlichen Abgriffe liegen nicht auf dem kritischen Pfad. Mit dem Unruhe-Profil (`0x1904`) sind es **+1,387 ns**.
