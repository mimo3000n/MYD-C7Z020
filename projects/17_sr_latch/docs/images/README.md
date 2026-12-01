# Dashboard-Screenshots (`17_sr_latch`)

Automatisch erzeugt und verifiziert über `common/scripts/make_screenshots_common.sh`.

| Datei | Quelle | Zeitpunkt | HW / SW | Auflösung & Größe | Ergebnis der Selbstprüfung |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `01_nor_overview.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-01 12:43:41 (Build `2026-12-01 12:32:38`) | `0x17020001` / `v1.1.4` | 1920×960 (92,302 B) | history=140, mode=NOR, Q=1 (HOLD) |
| `02_gated_sr_race.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-01 12:44:17 (Build `2026-12-01 12:32:38`) | `0x17020001` / `v1.1.4` | 1920×960 (102,664 B) | history=140, mode=GATED, race_cnt=1 |
| `03_waveform_mode_markers.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-01 12:44:52 (Build `2026-12-01 12:32:38`) | `0x17020001` / `v1.1.4` | 1920×960 (100,652 B) | history=141, transitions=5, min_gap=7, races=2, bounce_Q=0->1->0 |
| `04_dlatch_bounce.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-01 12:45:28 (Build `2026-12-01 12:32:38`) | `0x17020001` / `v1.1.4` | 1920×960 (103,391 B) | mode=DLATCH(3), q=1, dlatch_en1_flips=7, op=LOCKED, chg=9 |
| `05_event_log.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-01 12:45:43 (Build `2026-12-01 12:32:38`) | `0x17020001` / `v1.1.4` | 1920×960 (154,308 B) | events=20, overflow=0, dropped=0 |
