# Dashboard-Screenshots (`17_sr_latch`)

Automatisch erzeugt und verifiziert durch `./scripts/make_screenshots.sh`.

| Datei | Quelle | Zeitpunkt | HW / SW | Auflösung & Größe | Ergebnis der Selbstprüfung |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `01_nor_overview.png` | `live` (`http://192.168.50.2:8080`) | 2026-11-30 18:24:24 (Build `2026-11-30 17:42:40`) | `0x17020000` / `v1.1.0` | 1920×960 (99,774 B) | history=140, mode=NOR, Q=1 (HOLD) |
| `02_gated_sr_race.png` | `live` (`http://192.168.50.2:8080`) | 2026-11-30 18:25:00 (Build `2026-11-30 17:42:40`) | `0x17020000` / `v1.1.0` | 1920×960 (105,729 B) | history=140, mode=GATED, race_cnt=1 |
| `03_waveform_mode_markers.png` | `live` (`http://192.168.50.2:8080`) | 2026-11-30 18:25:35 (Build `2026-11-30 17:42:40`) | `0x17020000` / `v1.1.0` | 1920×960 (108,096 B) | history=140, transitions=5, min_gap=7, races=2, bounce_Q=0->1->0 |
| `04_dlatch_bounce.png` | `live` (`http://192.168.50.2:8080`) | 2026-11-30 18:25:38 (Build `2026-11-30 17:42:40`) | `0x17020000` / `v1.1.0` | 1920×960 (111,204 B) | mode=DLATCH(3), q=1, q_flips=4, op=LOCKED, chg=7 |
| `05_event_log.png` | `live` (`http://192.168.50.2:8080`) | 2026-11-30 18:25:40 (Build `2026-11-30 17:42:40`) | `0x17020000` / `v1.1.0` | 1920×960 (150,781 B) | events=18, overflow=0, dropped=0 |
