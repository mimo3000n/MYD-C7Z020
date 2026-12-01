# Dashboard-Screenshots (`17_sr_latch`)

Automatisch erzeugt und verifiziert durch `./scripts/make_screenshots.sh`.

| Datei | Quelle | Zeitpunkt | HW / SW | Auflösung & Größe | Ergebnis der Selbstprüfung |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `01_nor_overview.png` | `mock` (`http://127.0.0.1:8080`) | 2026-12-01 07:40:59 (Build `2026-11-30 12:34:56`) | `0x17020000` / `v1.1.4` | 1920×960 (92,420 B) | history=141, mode=NOR, Q=1 (HOLD) |
| `02_gated_sr_race.png` | `mock` (`http://127.0.0.1:8080`) | 2026-12-01 07:41:35 (Build `2026-11-30 12:34:56`) | `0x17020000` / `v1.1.4` | 1920×960 (103,000 B) | history=140, mode=GATED, race_cnt=1 |
| `03_waveform_mode_markers.png` | `mock` (`http://127.0.0.1:8080`) | 2026-12-01 07:42:10 (Build `2026-11-30 12:34:56`) | `0x17020000` / `v1.1.4` | 1920×960 (100,749 B) | history=140, transitions=5, min_gap=7, races=2, bounce_Q=0->1->0 |
| `04_dlatch_bounce.png` | `mock` (`http://127.0.0.1:8080`) | 2026-12-01 07:42:46 (Build `2026-11-30 12:34:56`) | `0x17020000` / `v1.1.4` | 1920×960 (103,051 B) | mode=DLATCH(3), q=0, dlatch_en1_flips=4, op=LOCKED, chg=8 |
| `05_event_log.png` | `mock` (`http://127.0.0.1:8080`) | 2026-12-01 07:42:48 (Build `2026-11-30 12:34:56`) | `0x17020000` / `v1.1.4` | 1920×960 (154,317 B) | events=19, overflow=0, dropped=0 |
