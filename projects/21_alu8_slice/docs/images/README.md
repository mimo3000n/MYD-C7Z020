# Dashboard-Screenshots (`21_alu8_slice`)

Automatisch erzeugt und verifiziert über `common/scripts/make_screenshots_common.sh`.

| Datei | Quelle | Zeitpunkt | HW / SW | Auflösung & Größe | Ergebnis der Selbstprüfung |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `01_21_alu8_slice.png` | `mock` (`http://127.0.0.1:18080`) | 2026-12-08 18:56:15 (Build `2026-12-01 12:32:38`) | `0x21010000` / `v0.1.0` | 1920×960 (159,342 B) | ADD 3C+0F, C4=1 between slices: R=0x4B Flags -, H=1, Modell/JS ok |
| `02_21_alu8_slice.png` | `mock` (`http://127.0.0.1:18080`) | 2026-12-08 18:56:16 (Build `2026-12-01 12:32:38`) | `0x21010000` / `v0.1.0` | 1920×960 (156,796 B) | ADD FF+01, carry ripples through both slices: R=0x00 Flags ZC, H=1, Modell/JS ok |
| `03_21_alu8_slice.png` | `mock` (`http://127.0.0.1:18080`) | 2026-12-08 18:56:17 (Build `2026-12-01 12:32:38`) | `0x21010000` / `v0.1.0` | 1920×960 (163,857 B) | ADD 7F+01, signed overflow: R=0x80 Flags NV, H=1, Modell/JS ok |
| `04_21_alu8_slice.png` | `mock` (`http://127.0.0.1:18080`) | 2026-12-08 18:56:18 (Build `2026-12-01 12:32:38`) | `0x21010000` / `v0.1.0` | 1920×960 (160,427 B) | SUB 00-01, borrow -> C=0: R=0xFF Flags N, H=0, Modell/JS ok |
| `05_21_alu8_slice.png` | `mock` (`http://127.0.0.1:18080`) | 2026-12-08 18:56:19 (Build `2026-12-01 12:32:38`) | `0x21010000` / `v0.1.0` | 1920×960 (162,601 B) | LSR 31 via right link sr_in/sr_out: R=0x18 Flags C, H=0, Modell/JS ok |
| `06_21_alu8_slice.png` | `mock` (`http://127.0.0.1:18080`) | 2026-12-08 18:56:22 (Build `2026-12-01 12:32:38`) | `0x21010000` / `v0.1.0` | 1920×960 (173,774 B) | BIST all 16 ops PASS: 2097152 Vektoren, 0 Fehler, sig 0x4E254190 = Vorhersage |
| `07_21_alu8_slice.png` | `mock` (`http://127.0.0.1:18080`) | 2026-12-08 18:56:24 (Build `2026-12-01 12:32:38`) | `0x21010000` / `v0.1.0` | 1920×960 (179,465 B) | BIST ADD with R0 stuck-at-0: 131072 Vektoren, 65536 Fehler, sig 0x27B724BC = Vorhersage |
