# 18_d_flipflop — Web-Dashboard & REST-API

## Architektur

- **Backend `sw/d_flipflop_web.py`:** liest und schreibt die Register über `/dev/mem` + `mmap` (`0x43C00000`) oder läuft mit `--mock` ohne Board. Nutzt `common/py/fpga_common.py` (`EventPoller`, `decode_usr_access_ts`) und `common/py/web_base.py` (HTTP-Server, `load_version_info`). Im Mock folgt die HW-Version der Datei `VERSION`.
- **Frontend `sw/web_ui/index.html`:** eine Seite mit vier Bereichen, Polling über die REST-API.

## Aufbau der Seite

| Bereich | Inhalt |
| :--- | :--- |
| oben links | Live-Schaltbild: Eingänge, 2-FF-Synchronisierer, Setup/Hold-Wächter, zwei Kästen (Modus 1: Master und Slave; Modus 0/2/3: D-Eingang und Q), Q und /Q |
| oben rechts | Modus, Policy, Eingänge (D, CLK, RST, CE, ASYNC RST, Prell-Ziel), Single-Step, Prell-Burst, Fenster setzen, Zähler |
| unten links | Wahrheitstabelle des aktiven Modus; die passende Zeile ist markiert, ein Klick setzt die Eingänge |
| unten rechts | Live-Waveform (D, CLK, M, S, Q, VIOL) und Hardware-Event-Log mit Zeitstempeln |

Kopfzeile: `LIVE 100 MHz` bzw. `MOCK MODE`, HW-Version, SW-Version und Build-Zeitstempel aus `USR_ACCESSE2`. Der Screenshot-Test bricht ab, wenn HW- oder SW-Version nicht zu `VERSION` passen.

## Screenshots (live, HW `0x18010001`, SW `v0.2.3`)

### 01 — D-Latch, EN=0

![D-Latch, EN=0](images/01_18_d_flipflop.png)

D=1, EN=0: Links steht der D-Eingang nach dem Synchronisierer (1), rechts der Latch-Ausgang Q (0). Das Latch hält, solange EN=0 ist. Die Wahrheitstabelle markiert „Speichern (Hold)“.

### 02 — Master-Slave, Ruhezustand

![Master-Slave, Ruhezustand](images/02_18_d_flipflop.png)

Modus 1, CLK=0, D=0. Master und Slave stehen auf 0. Die Tabelle zeigt die zwei Phasen: Bei CLK=0 ist der Master transparent, an der steigenden Flanke oder per Single-Step übernimmt der Slave.

### 03 — D-Wechsel ohne Flanke

![D-Wechsel ohne Flanke](images/03_18_d_flipflop.png)

Fenster Setup 4 / Hold 3 gesetzt, D wechselt bei CLK=0. In der Waveform folgt M dem D, S und Q bleiben 0. **VIOL bleibt 0**, weil keine Flanke kam: Setup und Hold gelten nur rund um eine Flanke. Echte Verletzungen sind über den Browser nicht erzeugbar (Millisekunden zwischen zwei Zugriffen, das Fenster ist höchstens 150 ns lang).

### 04 — Prell-Burst im Master-Slave

![Prell-Burst im Master-Slave](images/04_18_d_flipflop.png)

Der Prellgenerator schaltet D achtmal im Abstand von 125 ms um (Event-Log: `dt = 125000 us`). Der Master springt bei CLK=0 jedes Mal mit, Slave und Q bleiben 0, `Q-WECHSEL` = 0. Ein Flipflop sieht nur den Wert an der Flanke. Zum Vergleich: Im D-Latch (Modus 0) läuft das Prellen bei EN=1 bis Q durch.

## REST-Endpunkte (`http://192.168.50.2:8080`)

| Methode | Pfad | Inhalt |
| :--- | :--- | :--- |
| GET | `/api/status` | Register, Zähler, `ticks_now`, `version`, `hw_version_expected`, `sw_version`, `build_ts` |
| GET | `/api/events?since_id=N&limit=M` | Event-Log mit Zeitstempeln (`t_us`, `dt_us`), Modus, Master/Slave, Q |
| POST | `/api/ctrl` | `mode`, `viol_policy`, `async_rst_sel`, `ce_en`, `soft_reset`, `clear_cnt`, `step_clk`, `bounce_trig`, `clear_events` |
| POST | `/api/inputs` | `d_in`, `en_in`, `rst_in`, `bounce_target`, `setup_win`, `hold_win` |

Nicht übergebene Felder bleiben unverändert. Beispiel Single-Step:

```bash
curl -s -X POST -d '{"step_clk":1}' http://192.168.50.2:8080/api/ctrl
```

Liste aller Bilder mit Aufnahmezeit und Selbstprüfung: [images/README.md](images/README.md).
