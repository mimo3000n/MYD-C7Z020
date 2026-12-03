# Dashboard-Screenshots (`18_d_flipflop`)

Automatisch erzeugt und verifiziert über `common/scripts/make_screenshots_common.sh`.

| Datei | Quelle | Zeitpunkt | HW / SW | Auflösung & Größe | Ergebnis der Selbstprüfung |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `01_18_d_flipflop.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-03 11:40:45 (Build `2026-12-03 11:39:47`) | `0x18050000` / `v0.7.0` | 1920×960 (174,003 B) | Initial D-Latch view (mode=0, Q=0 / 1, hist=1) |
| `02_18_d_flipflop.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-03 11:40:46 (Build `2026-12-03 11:39:47`) | `0x18050000` / `v0.7.0` | 1920×960 (184,234 B) | Master-Slave mode (mode=1, Q=0 / 1, hist=3) |
| `03_18_d_flipflop.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-03 11:40:47 (Build `2026-12-03 11:39:47`) | `0x18050000` / `v0.7.0` | 1920×960 (190,034 B) | Setup/Hold window set, D toggle without edge (no violation) (mode=1, Q=0 / 1, hist=7) |
| `04_18_d_flipflop.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-03 11:40:49 (Build `2026-12-03 11:39:47`) | `0x18050000` / `v0.7.0` | 1920×960 (193,954 B) | Bounce burst view (mode=1, Q=0 / 1, hist=10) |
| `05_18_d_flipflop.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-03 11:40:50 (Build `2026-12-03 11:39:47`) | `0x18050000` / `v0.7.0` | 1920×960 (207,834 B) | Stimulus sweep -16..+16, mode 1, window 4/3 (setup 4, hold 3) |
| `06_18_d_flipflop.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-03 11:40:53 (Build `2026-12-03 11:39:47`) | `0x18050000` / `v0.7.0` | 1920×960 (207,052 B) | 6-NAND view D=1 CLK=1 Q=1 G1..G6=101010 |
| `07_18_d_flipflop.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-03 11:40:55 (Build `2026-12-03 11:39:47`) | `0x18050000` / `v0.7.0` | 1920×960 (210,667 B) | LFSR sweep x32, mode 1, window 4/3, Q=1 in % at violations: [53, 53, 53, 50, 66, 47, 41] |
