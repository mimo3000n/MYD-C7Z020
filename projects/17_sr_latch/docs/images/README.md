# Dashboard-Screenshots (`17_sr_latch`)

Automatisch erzeugt und verifiziert durch `./scripts/make_screenshots.sh`.

| Datei | Quelle | Zeitpunkt | HW / SW | Auflösung & Größe | Ergebnis der Selbstprüfung |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `01_nor_overview.png` | `live` (`http://192.168.50.2:8080`) | 2026-11-30 23:02:33 (Build `2026-11-30 17:42:40`) | `0x17020000` / `v1.1.3` | 1920×960 (92,520 B) | history=141, mode=NOR, Q=1 (HOLD) |
| `02_gated_sr_race.png` | `live` (`http://192.168.50.2:8080`) | 2026-11-30 23:03:08 (Build `2026-11-30 17:42:40`) | `0x17020000` / `v1.1.3` | 1920×960 (102,866 B) | history=140, mode=GATED, race_cnt=1 |
| `03_waveform_mode_markers.png` | `live` (`http://192.168.50.2:8080`) | 2026-11-30 23:03:44 (Build `2026-11-30 17:42:40`) | `0x17020000` / `v1.1.3` | 1920×960 (101,183 B) | history=140, transitions=5, min_gap=7, races=2, bounce_Q=0->1->0 |
| `04_dlatch_bounce.png` | `live` (`http://192.168.50.2:8080`) | 2026-11-30 23:04:20 (Build `2026-11-30 17:42:40`) | `0x17020000` / `v1.1.3` | 1920×960 (103,087 B) | mode=DLATCH(3), q=1, dlatch_en1_flips=7, op=LOCKED, chg=9 |
| `05_event_log.png` | `live` (`http://192.168.50.2:8080`) | 2026-11-30 23:04:22 (Build `2026-11-30 17:42:40`) | `0x17020000` / `v1.1.3` | 1920×960 (155,438 B) | events=20, overflow=0, dropped=0 |
