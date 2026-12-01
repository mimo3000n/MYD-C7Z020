# Dashboard-Screenshots (`17_sr_latch`)

Automatisch erzeugt und verifiziert über `common/scripts/make_screenshots_common.sh`.

| Datei | Quelle | Zeitpunkt | HW / SW | Auflösung & Größe | Ergebnis der Selbstprüfung |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `01_nor_overview.png` | `mock` (`http://127.0.0.1:18080`) | 2026-12-01 08:12:05 (Build `2026-11-30 12:34:56`) | `0x17020000` / `v1.1.4` | 1920×960 (92,463 B) | history=140, mode=NOR, Q=1 (HOLD) |
| `02_gated_sr_race.png` | `mock` (`http://127.0.0.1:18080`) | 2026-12-01 08:12:41 (Build `2026-11-30 12:34:56`) | `0x17020000` / `v1.1.4` | 1920×960 (103,324 B) | history=141, mode=GATED, race_cnt=1 |
| `03_waveform_mode_markers.png` | `mock` (`http://127.0.0.1:18080`) | 2026-12-01 08:13:16 (Build `2026-11-30 12:34:56`) | `0x17020000` / `v1.1.4` | 1920×960 (100,749 B) | history=140, transitions=5, min_gap=7, races=2, bounce_Q=0->1->0 |
| `04_dlatch_bounce.png` | `mock` (`http://127.0.0.1:18080`) | 2026-12-01 08:13:52 (Build `2026-11-30 12:34:56`) | `0x17020000` / `v1.1.4` | 1920×960 (102,845 B) | mode=DLATCH(3), q=0, dlatch_en1_flips=4, op=LOCKED, chg=8 |
| `05_event_log.png` | `mock` (`http://127.0.0.1:18080`) | 2026-12-01 08:14:06 (Build `2026-11-30 12:34:56`) | `0x17020000` / `v1.1.4` | 1920×960 (153,918 B) | events=19, overflow=0, dropped=0 |
