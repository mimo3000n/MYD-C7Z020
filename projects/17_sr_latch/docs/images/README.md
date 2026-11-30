# Dashboard-Screenshots (`17_sr_latch`)

Automatisch erzeugt und verifiziert durch `./scripts/make_screenshots.sh`.

| Datei | Quelle | Zeitpunkt | HW / SW | Auflösung & Größe | Ergebnis der Selbstprüfung |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `01_nor_overview.png` | `mock` (`http://127.0.0.1:8080`) | 2026-11-30 18:05:45 (Build `2026-11-30 12:34:56`) | `0x17020000` / `v1.1.0` | 1920×960 (99,979 B) | history=140, mode=NOR, Q=1 (HOLD) |
| `02_gated_sr_race.png` | `mock` (`http://127.0.0.1:8080`) | 2026-11-30 18:06:20 (Build `2026-11-30 12:34:56`) | `0x17020000` / `v1.1.0` | 1920×960 (106,216 B) | history=140, mode=GATED, race_cnt=1 |
| `03_waveform_mode_markers.png` | `mock` (`http://127.0.0.1:8080`) | 2026-11-30 18:06:55 (Build `2026-11-30 12:34:56`) | `0x17020000` / `v1.1.0` | 1920×960 (107,975 B) | history=140, transitions=5, min_gap=7, races=2, bounce_Q=0->1->0 |
| `04_dlatch_bounce.png` | `mock` (`http://127.0.0.1:8080`) | 2026-11-30 18:06:57 (Build `2026-11-30 12:34:56`) | `0x17020000` / `v1.1.0` | 1920×960 (111,237 B) | mode=DLATCH(3), q=0, op=LOCKED, chg=6 |
| `05_event_log.png` | `mock` (`http://127.0.0.1:8080`) | 2026-11-30 18:06:59 (Build `2026-11-30 12:34:56`) | `0x17020000` / `v1.1.0` | 1920×960 (149,310 B) | events=17, overflow=0, dropped=0 |
