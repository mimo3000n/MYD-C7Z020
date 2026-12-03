# 18_d_flipflop — Web-Dashboard & REST-API

## Architektur

- **Backend `sw/d_flipflop_web.py`:** liest und schreibt die Register über `/dev/mem` + `mmap` (`0x43C00000`) oder läuft mit `--mock` ohne Board. Nutzt `common/py/fpga_common.py` (`EventPoller`, `decode_usr_access_ts`) und `common/py/web_base.py` (HTTP-Server, `load_version_info`). Im Mock folgt die HW-Version der Datei `VERSION`.
- **Frontend `sw/web_ui/index.html`:** eine Seite mit vier Bereichen, Polling über die REST-API.

## Aufbau der Seite

| Bereich | Inhalt |
| :--- | :--- |
| oben links | Umschalter `Block` / `6-NAND`. Block: Eingänge, 2-FF-Synchronisierer, Setup/Hold-Wächter, zwei Kästen (Modus 1: Master und Slave; Modus 0/2/3: D-Eingang und Q), Q und /Q. 6-NAND: Gatterbild G1–G6, siehe unten |
| oben rechts | Modus, Policy, Eingänge (D, CLK, RST, CE, ASYNC RST, Prell-Ziel), Single-Step, Prell-Burst, Fenster setzen, Stimulus (Puls, Sweep −16…+16 mit Ergebnisleiste, Wiederholung ×1/×8/×32), Zähler |
| unten links | Wahrheitstabelle des aktiven Modus; die passende Zeile ist markiert, ein Klick setzt die Eingänge |
| unten rechts | Live-Waveform (D, CLK, M, S, Q, VIOL) und Hardware-Event-Log mit Zeitstempeln. VIOL in der Waveform: `viol_cnt` ist seit dem letzten Sample gestiegen. VIOL/CDC im Log: dieses Event war selbst eine Verletzung bzw. ein D-Wechsel (`viol_hit`/`cdc_hit`). Lief das Event-FIFO über, erscheint im Kopf „FIFO voll: N verworfen“, bis das Event-Log gelöscht wird |

Kopfzeile: `LIVE 100 MHz` bzw. `MOCK MODE`, HW-Version, SW-Version und Build-Zeitstempel aus `USR_ACCESSE2`. Der Screenshot-Test bricht ab, wenn HW- oder SW-Version nicht zu `VERSION` passen.

## Screenshots (live, HW `0x18050000`, SW `v0.7.0`)

### 01 — D-Latch, EN=0

![D-Latch, EN=0](images/01_18_d_flipflop.png)

D=1, EN=0: Links steht der D-Eingang nach dem Synchronisierer (1), rechts der Latch-Ausgang Q (0). Das Latch hält, solange EN=0 ist. Die Wahrheitstabelle markiert „Speichern (Hold)“.

### 02 — Master-Slave, Ruhezustand

![Master-Slave, Ruhezustand](images/02_18_d_flipflop.png)

Modus 1, CLK=0, D=0. Master und Slave stehen auf 0. Die Tabelle zeigt die zwei Phasen: Bei CLK=0 ist der Master transparent, an der steigenden Flanke oder per Single-Step übernimmt der Slave.

### 03 — D-Wechsel ohne Flanke

![D-Wechsel ohne Flanke](images/03_18_d_flipflop.png)

Fenster Setup 4 / Hold 3 gesetzt, D wechselt bei CLK=0. In der Waveform folgt M dem D, S und Q bleiben 0. **VIOL bleibt 0**, weil keine Flanke kam: Setup und Hold gelten nur rund um eine Flanke. Mit einzelnen Klicks lassen sich keine Verletzungen erzeugen (Millisekunden zwischen zwei Zugriffen, das Fenster ist höchstens 150 ns lang); dafür gibt es den Stimulus, siehe Bild 05.

### 04 — Prell-Burst im Master-Slave

![Prell-Burst im Master-Slave](images/04_18_d_flipflop.png)

Der Prellgenerator schaltet D achtmal im Abstand von 125 ms um (Event-Log: `dt = 125000 us`). Der Master springt bei CLK=0 jedes Mal mit, Slave und Q bleiben 0, `Q-WECHSEL` = 0. Ein Flipflop sieht nur den Wert an der Flanke. Zum Vergleich: Im D-Latch (Modus 0) läuft das Prellen bei EN=1 bis Q durch.

### 05 — Stimulus-Sweep im Master-Slave

![Stimulus-Sweep](images/05_18_d_flipflop.png)

Modus 1, Fenster Setup 4 / Hold 3, Policy 0, D-Ziel 1. Ein Klick auf `Sweep −16…+16` lässt die Hardware 33 Pulse erzeugen. Jede Zelle ist ein Offset mit dem Q-Wert danach: grün ok, cyan Setup-Verletzung (−3…0), orange Hold-Verletzung (+1…+3), rot umrandet die Flanke selbst. Links davon übernimmt das Flipflop den neuen Wert 1, rechts den alten Wert 0. Die Leiste deckt sich mit dem Fensterbalken darüber.

### 06 — 6-NAND-Ansicht nach der Flanke

![6-NAND-Ansicht](images/06_18_d_flipflop.png)

Modus 1, D=1, dann CLK 0→1. G2 (`/S`) liegt auf 0 (orange) und setzt das Ausgangs-Latch: Q=G5=1, /Q=G6=0. G3 (`/R`) bleibt 1, G4=0, G1=1. Ein D-Wechsel jetzt änderte nur G4, Q bliebe 1. Die Selbstprüfung des Screenshots rechnet alle sechs Gatter aus D, CLK und Q nach.

### 07 — LFSR-Statistik

![LFSR-Statistik](images/07_18_d_flipflop.png)

Modus 1, Fenster 4/3, Policy 3 (LFSR), Sweep mit ×32. Jede Zelle zeigt, in wie viel Prozent der 32 Läufe Q=1 wurde. Außerhalb des Fensters ist das Ergebnis fest (100 % links, 0 % rechts), in den sieben Verletzungen liegt es um 50 %. Die Selbstprüfung des Screenshots verlangt 33 Zellen, 4 Setup- und 3 Hold-Zellen und mindestens einen Wert strikt zwischen 0 und 100.

## 6-NAND-Ansicht

Die zweite Ansicht in Q1 zeigt das D-Flipflop als klassische Schaltung aus sechs NAND-Gattern (Struktur des 74x74, ohne Preset/Clear):

| Gatter | Gleichung | Bedeutung |
| :--- | :--- | :--- |
| G1 | `NAND(G4, G2)` | bei CLK=0 gleich D |
| G2 | `NAND(G1, CLK)` | `/S`, 0 setzt Q |
| G3 | `NAND(G2, CLK, G4)` | `/R`, 0 löscht Q |
| G4 | `NAND(G3, D)` | bei CLK=0 gleich /D |
| G5 | `NAND(G2, G6)` | Q |
| G6 | `NAND(G3, G5)` | /Q |

- **CLK=0:** `/S` = `/R` = 1, das Ausgangs-Latch G5/G6 hält. G1/G4 folgen D.
- **Steigende Flanke:** Je nach D fällt genau einer von `/S` oder `/R` auf 0 und schreibt Q.
- **CLK=1:** Das aktive Gatter sperrt den Eingang. G4 (bei Q=0) bzw. G1 (bei Q=1) sind festgelegt, ein D-Wechsel erreicht den Ausgang nicht.

**Kein Master-Slave aus zwei Latches.** Mit sechs NANDs entsteht ein flankengesteuertes Flipflop aus drei SR-Latches. Ein Master-Slave aus zwei getakteten D-Latches braucht 2 × 4 NAND plus Inverter. Von außen verhalten sich beide gleich, die Innenknoten nicht. Darum heißen die Gruppen im Bild „Eingang (≈Master)“ und „Ausgang (Slave)“.

Die Gatterwerte werden nicht einzeln gemessen. `nandEval(d, clk, q)` leitet den stabilen Zustand aus D, CLK und dem Hardware-Q ab. `scripts/test_sw.sh` prüft mit Node, dass dieser Zustand für alle acht Kombinationen ein Fixpunkt der sechs Gleichungen ist und dass Flanke, D-Wechsel bei CLK=1 und fallende Flanke wie bei einem D-FF wirken (20 Checks). Die gewählte Ansicht merkt sich der Browser.

Im Mock ist Q kein echtes Flipflop (abgeleitet aus einem Zählerbit). Die NAND-Ansicht bleibt in sich stimmig, Q kann dort aber nach einer Flanke vom D-Wert abweichen.

## REST-Endpunkte (`http://192.168.50.2:8080`)

| Methode | Pfad | Inhalt |
| :--- | :--- | :--- |
| GET | `/api/status` | Register, Zähler, `ticks_now`, `version`, `hw_version_expected`, `sw_version`, `build_ts`, `evt_overflow`, `evt_dropped` |
| GET | `/api/events?since_id=N&limit=M` | `overflow`/`dropped` aus `EVT_STATUS`; Event-Log mit Zeitstempeln (`t_us`, `dt_us`), Modus, Master/Slave, Q; `viol_flag`/`cdc_flag` sticky, `viol_hit`/`cdc_hit` für das einzelne Event (aus `STATUS[9]`/`[10]`, HW < `0x18030000`: gleich den Flags) |
| POST | `/api/ctrl` | `mode`, `viol_policy`, `async_rst_sel`, `ce_en`, `soft_reset`, `clear_cnt`, `step_clk`, `bounce_trig`, `clear_events` |
| POST | `/api/inputs` | `d_in`, `en_in`, `rst_in`, `bounce_target`, `setup_win`, `hold_win` |
| POST | `/api/stim` | `offset` (−128…+127), `d` → `setup`, `hold`, `q` |
| POST | `/api/sweep` | `from`, `to` (−64…+64), `d`, `repeat` (1…64, höchstens 4096 Pulse) → Modus, Fenster, Policy, `repeat` und je Offset das letzte Ergebnis plus `n`, `q1`, `su_n`, `ho_n` |

Nicht übergebene Felder bleiben unverändert. Beispiel Single-Step:

```bash
curl -s -X POST -d '{"step_clk":1}' http://192.168.50.2:8080/api/ctrl
```

Im Mock (`--mock`) rechnet `stim_model()` dasselbe Verhalten wie das RTL; gegen die Simulation geprüft in 468 Fällen (Modus 1–3, CE, Policy 0–2, D, offset −6…+6).

Liste aller Bilder mit Aufnahmezeit und Selbstprüfung: [images/README.md](images/README.md).
