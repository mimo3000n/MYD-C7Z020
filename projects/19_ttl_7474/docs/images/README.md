# Dashboard-Screenshots (`19_ttl_7474`)

Automatisch erzeugt und verifiziert über `common/scripts/make_screenshots_common.sh`.

| Datei | Quelle | Zeitpunkt | HW / SW | Auflösung & Größe | Ergebnis der Selbstprüfung |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `01_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-06 11:16:59 (Build `2026-12-05 23:11:15`) | `0x19010000` / `v0.1.0` | 1920×960 (214,650 B) | Ruhezustand FF1: G1..G6=011101, Q=0, beide Modelle gleich |
| `02_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-06 11:17:01 (Build `2026-12-05 23:11:15`) | `0x19010000` / `v0.1.0` | 1920×960 (231,675 B) | D1=1, dann CP1: beide Modelle Q1=1, G1..G6=101010 |
| `03_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-06 11:17:04 (Build `2026-12-05 23:11:15`) | `0x19010000` / `v0.1.0` | 1920×960 (254,429 B) | Einzelschritt: G=101001, naechster Schritt schaltet G5 |
| `04_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-06 11:17:06 (Build `2026-12-05 23:11:15`) | `0x19010000` / `v0.1.0` | 1920×960 (256,173 B) | Rennen D1+CP1 in einem Zugriff: Ausgangs-Latch schwingt (osc_flag) |
| `05_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-06 11:17:08 (Build `2026-12-05 23:11:15`) | `0x19010000` / `v0.1.0` | 1920×960 (259,807 B) | Sweep D->1, offset -4..+3: Gatter NNNNXAAA (Setup 1 Schritt, Hold 0) |
| `06_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-06 11:17:10 (Build `2026-12-05 23:11:15`) | `0x19010000` / `v0.1.0` | 1920×960 (274,623 B) | Metastabilitaet, Jitter p=1/4: 1000 Läufe · P(Q=1) = 0.671 · ungelöst: 0 · τ = 2.25 Schritte |
| `07_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-06 11:17:13 (Build `2026-12-05 23:11:15`) | `0x19010000` / `v0.1.0` | 1920×960 (278,075 B) | Kette FF1->FF2 nach zwei CP1-Pulsen: Q1=Q2=1, Ansicht FF2 |
