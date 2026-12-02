# Dashboard-Screenshots (`17_sr_latch`)

Automatisch erzeugt und verifiziert über `common/scripts/make_screenshots_common.sh`.

| Datei | Quelle | Zeitpunkt | HW / SW | Auflösung & Größe | Ergebnis der Selbstprüfung |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `01_nor_overview.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-01 13:36:56 (Build `2026-12-01 12:32:38`) | `0x17020001` / `v1.1.6` | 1920×960 (92,508 B) | history=141, mode=NOR, Q=1 (HOLD) |
| `02_gated_sr_race.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-01 13:37:32 (Build `2026-12-01 12:32:38`) | `0x17020001` / `v1.1.6` | 1920×960 (102,985 B) | history=140, mode=GATED, race_cnt=1 |
| `03_waveform_mode_markers.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-01 13:38:07 (Build `2026-12-01 12:32:38`) | `0x17020001` / `v1.1.6` | 1920×960 (101,276 B) | history=140, transitions=5, min_gap=7, races=2, bounce_Q=0->1->0 |
| `04_dlatch_bounce.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-01 13:38:43 (Build `2026-12-01 12:32:38`) | `0x17020001` / `v1.1.6` | 1920×960 (102,617 B) | mode=DLATCH(3), q=1, dlatch_en1_flips=3, op=LOCKED, chg=9 |
| `05_event_log.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-01 13:38:58 (Build `2026-12-01 12:32:38`) | `0x17020001` / `v1.1.6` | 1920×960 (155,377 B) | events=20, overflow=0, dropped=0 |
