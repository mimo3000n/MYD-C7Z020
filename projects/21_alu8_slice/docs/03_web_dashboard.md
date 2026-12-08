# 21_alu8_slice — Web-Dashboard & REST-API

## Architektur

`sw/alu8_slice_web.py` (Python 3, Standardbibliothek + `common/py`) greift über `/dev/mem` auf die Register zu und liefert `sw/web_ui/index.html` aus. Mit `--mock` ersetzt `MockRegs` die Hardware durch eine Registerbank mit demselben Verhalten (Kern aus `alu_model.py`, BIST läuft künstlich 1 s mit Fortschritt). Hardware- und Mock-Pfad teilen sich die gesamte Dekodierung, nur `_rd32`/`_wr32` unterscheiden sich.

## Aufbau der Seite

| Bereich | Inhalt |
| :--- | :--- |
| Operanden & Operation | Bit-Schalter A/B, Cin, 16 Opcodes, Grenzfälle; Kasten „ohne / mit Vorzeichen“, der zeigt, warum C und V verschieden sind |
| Ergebnis & Scheiben | R, Flags (gestrichelt = nicht in UPD), beide Scheiben mit A, B', F, P/G/Z, ci/co; C4, C8 und die Rechtsverbindung leuchten, wenn aktiv |
| Selbsttest | OP-Maske, Injektion, Start/Abbruch, Fortschritt; gemessen gegen vorhergesagt für Vektoren, Fehler, Signatur; erster Fehler |
| Event-Log | ein Eintrag je Änderung von {Flags, OP, R} |

Zwei Prüfmarken laufen bei jeder Abfrage mit: **Modell ✓** vergleicht R, Flags, UPD, H und P/G/Z beider Scheiben aus der Hardware mit `alu_model.py` (`model_check` im Status), **JS ✓** vergleicht R und Flags mit dem JS-Modell im Browser (zwischen `// ALU-EVAL-BEGIN` und `// ALU-EVAL-END`, von `test_sw.sh` über alle Vektoren gegen die Verilog-Signatur geprüft).

## Screenshots (Mock, HW `0x21010000`, SW `v0.1.0`)

### 01 — ADD 3C+0F

![01](images/01_21_alu8_slice.png)

C + F läuft in der unteren Scheibe über, C4 = 1 trägt in die obere.

### 02 — ADD FF+01

![02](images/02_21_alu8_slice.png)

Der Übertrag läuft durch beide Scheiben: Z = 1, C = 1. Ohne Vorzeichen 256 (zu groß), mit Vorzeichen −1 + 1 = 0 (kein Überlauf).

### 03 — ADD 7F+01

![03](images/03_21_alu8_slice.png)

127 + 1 = −128 mit Vorzeichen: V = 1, N = 1, aber C = 0.

### 04 — SUB 00−01

![04](images/04_21_alu8_slice.png)

Borgen → C = 0 (Konvention 6502/ARM, wie 04). B' in den Scheiben ist ~B.

### 05 — LSR 31

![05](images/05_21_alu8_slice.png)

Rechtsverbindung: A4 wandert von der oberen in die untere Scheibe, A0 wird C.

### 06 — BIST über alle 16 OPs

![06](images/06_21_alu8_slice.png)

2 097 152 Vektoren, 0 Fehler, Signatur `0x4E254190` = Vorhersage.

### 07 — BIST ADD mit R0 stuck-at-0

![07](images/07_21_alu8_slice.png)

65 536 Fehler, wie vorhergesagt; erster Fehler bei A = 01, B = 00.

## REST-Endpunkte (`http://192.168.50.2:8080`)

| Methode | Pfad | Body | Wirkung |
| :--- | :--- | :--- | :--- |
| GET | `/api/status` | | Version, Operanden, Ergebnis, Scheiben, `model_check`, `selftest` (mit `expected`, `sig_ok`, `err_ok`) |
| GET | `/api/events?since_id=N&limit=M` | | Events mit R, OP, Flags; `overflow`, `dropped` |
| POST | `/api/operands` | `{a, b, op, cin}` | ein Schreibzugriff auf OPERANDS; `op` auch als Name (`"SUB"`); fehlende Felder bleiben |
| POST | `/api/selftest` | `{action: "start", opmask, inject: {mode, sel}}` oder `{action: "abort"}` | 400 bei laufendem BIST, `sel` 12 (C4) erst in Stufe 2 |
| POST | `/api/ctrl` | `{soft_reset}`, `{clear_events}` | `model` > 0 wird abgelehnt |

Beispiel, BIST ohne Browser:

~~~bash
B=http://192.168.50.2:8080; J='Content-Type: application/json'
curl -s -X POST -H "$J" -d '{"action":"start","opmask":65535,"inject":{"mode":0}}' $B/api/selftest >/dev/null
curl -s $B/api/status | python3 -c "import json,sys; t=json.load(sys.stdin)['selftest']; print(t['pass'], hex(t['sig']), t['sig_ok'])"
~~~
