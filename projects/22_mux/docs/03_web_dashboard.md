# 22_mux — Web-Dashboard & REST-API

## Architektur

`sw/mux_web.py` (Python 3, Standardbibliothek + `common/py`) greift über `/dev/mem` auf die Register zu und liefert `sw/web_ui/index.html` aus. Projektspezifisch sind nur zwei Stellen: `IO_SPEC` (Namen und Lage der Bitfelder) und `core_model()` (Verhaltensmodell des Kerns für den Mock und die Tests). Das Dashboard baut Schalter, LEDs und Tabellenspalten aus `IO_SPEC` auf. Mit `--mock` ersetzt eine Registerbank mit demselben Verhalten die Hardware.

## Aufbau der Seite

| Bereich | Inhalt |
| :--- | :--- |
| Eingänge | Bit-Schalter für d[3:0] und sel[1:0]; darunter je Bit „A“: Bit kommt vom Auto-Zähler (blau) statt vom Schalter |
| Blockdiagramm | alle Ein- und Ausgänge live (grün = 1, grau = 0); im mux4- und mux2-Symbol zeigt eine Schalterlinie den gewählten Eingang; `err` rot bei Uneinigkeit, ERR_CNT |
| Auto-Zähler | Run, Teiler 2^n (0 = 100 MHz … 27 ≈ 0,75 Hz), Step, Zähler/Fehler 0, soft_reset; Anzeige Zähler, ERR_CNT, AUX |
| Ausgänge | LEDs für mux2 und die vier mux4 |
| Wahrheitstabelle | jede gesehene Eingangskombination mit allen Ausgängen, neueste oben (bis 64 Zeilen); x und y aus SNAP, daher auch bei laufendem Zähler zusammengehörig |
| Event-Log | ein Eintrag je Änderung der Ausgänge, Zeit in µs (32-Bit-Zeitzähler in Software auf 64 Bit erweitert); bei laufendem Zähler nur `err` |

Zwei Versuche, die sich lohnen:

- **Alle 64 Kombinationen:** alle sechs „A“ an, Teiler 0, Run. ERR_CNT bleibt 0; jede Tabellenzeile muss die Mux-Regel erfüllen.
- **Mux als Serialisierer:** d fest (z. B. 0110), „A“ nur bei sel, Teiler 24 (≈ 6 Schritte/s). Die mux4-LEDs zeigen nacheinander d0, d1, d2, d3.

## Screenshots (HW `0x22010000`, SW `v0.1.0`)

### 01 — nach soft_reset

![01](images/01_22_mux.png)

d = 0000, sel = 0: alle Ausgänge 0.

### 02 — d0, d2 und sel = 2 per Klick

![02](images/02_22_mux.png)

sel = 2 wählt d2 = 1: alle vier mux4 zeigen 1. mux2 nimmt d0 (sel[0] = 0) und zeigt ebenfalls 1.

### 03 — Auto-Zähler über alle 6 Eingänge

![03](images/03_22_mux.png)

Der Zähler läuft einige Sekunden; die Wahrheitstabelle füllt sich mit Kombinationen, alle Zeilen erfüllen die Mux-Regel.

## REST-Endpunkte (`http://192.168.50.2:8080`)

| Methode | Pfad | Körper / Parameter | Wirkung |
| :--- | :--- | :--- | :--- |
| GET | `/api/status` | – | Versionen, Spec, run/div, x_in/mask, x/y (aus SNAP), Felder `in`/`out`, err_cnt, auto_cnt, Event-Zähler |
| GET | `/api/events` | `since_id`, `limit` | Event-Liste ab ID |
| POST | `/api/inputs` | `{"x": n, "mask": m}` oder benannt `{"d": 6, "sel": 2}` | Eingänge und Maske setzen |
| POST | `/api/ctrl` | `run`, `div`, `step`, `clear_cnt`, `soft_reset`, `clear_events` | Auto-Zähler und Reset |
| POST | `/api/cfg` | `{"cfg": n}` | LA_CFG (in Stufe 1 ohne Wirkung) |

Fehlerhafte Werte (z. B. `div` > 31, `mask` > 0xFFFF) beantwortet das Backend mit HTTP 400.
