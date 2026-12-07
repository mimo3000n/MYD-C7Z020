# Dashboard-Screenshots (`19_ttl_7474`)

Automatisch erzeugt und verifiziert über `common/scripts/make_screenshots_common.sh`.

| Datei | Quelle | Zeitpunkt | HW / SW | Auflösung & Größe | Ergebnis der Selbstprüfung |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `01_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-07 13:02:44 (Build `2026-12-07 11:54:07`) | `0x19030000` / `v0.3.0` | 1920×960 (215,445 B) | Ruhezustand FF1: G1..G6=011101, Q=0, beide Modelle gleich |
| `02_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-07 13:02:46 (Build `2026-12-07 11:54:07`) | `0x19030000` / `v0.3.0` | 1920×960 (232,866 B) | D1=1, dann CP1: beide Modelle Q1=1, G1..G6=101010 |
| `03_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-07 13:02:49 (Build `2026-12-07 11:54:07`) | `0x19030000` / `v0.3.0` | 1920×960 (254,953 B) | Einzelschritt: G=101001, naechster Schritt schaltet G5 |
| `04_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-07 13:02:51 (Build `2026-12-07 11:54:07`) | `0x19030000` / `v0.3.0` | 1920×960 (255,960 B) | Rennen D1+CP1 in einem Zugriff: Ausgangs-Latch schwingt (osc_flag) |
| `05_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-07 13:02:52 (Build `2026-12-07 11:54:07`) | `0x19030000` / `v0.3.0` | 1920×960 (260,318 B) | Sweep D->1, offset -4..+3: Gatter NNNNXAAA (Setup 1 Schritt, Hold 0) |
| `06_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-07 13:02:54 (Build `2026-12-07 11:54:07`) | `0x19030000` / `v0.3.0` | 1920×960 (276,509 B) | Metastabilitaet, Jitter p=1/4: 1000 Läufe bei Offset 0 · P(Q=1) = 0.690 · ungelöst: 0 · τ = 2.08 Schritte |
| `07_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-07 13:02:58 (Build `2026-12-07 11:54:07`) | `0x19030000` / `v0.3.0` | 1920×960 (282,667 B) | Kette FF1->FF2 nach zwei CP1-Pulsen: Q1=Q2=1, Ansicht FF2 |
| `08_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-07 13:03:01 (Build `2026-12-07 11:54:07`) | `0x19030000` / `v0.3.0` | 1920×960 (290,107 B) | Laufzeit 4, Traegheit: Sweep -16..+12 nur Offset 0 schwingt; 1000 Läufe bei Offset 0 · P(Q=1) = 0.534 · ungelöst: 0 · τ = 3.90 Schritte |
| `09_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-07 13:03:04 (Build `2026-12-07 11:54:07`) | `0x19030000` / `v0.3.0` | 1920×960 (290,895 B) | G4 steigend 1 / fallend 4: Rennfenster bei -3; 1000 Läufe bei Offset -3 · P(Q=1) = 0.294 · ungelöst: 0 · τ = 2.97 Schritte |
