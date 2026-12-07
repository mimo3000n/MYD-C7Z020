# Dashboard-Screenshots (`19_ttl_7474`)

Automatisch erzeugt und verifiziert über `common/scripts/make_screenshots_common.sh`.

| Datei | Quelle | Zeitpunkt | HW / SW | Auflösung & Größe | Ergebnis der Selbstprüfung |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `01_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-07 21:56:50 (Build `2026-12-07 15:11:57`) | `0x19040000` / `v0.4.1` | 1920×960 (215,341 B) | Ruhezustand FF1: G1..G6=011101, Q=0, beide Modelle gleich; je Gatter aus (1/1, abgeblendet) |
| `02_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-07 21:56:52 (Build `2026-12-07 15:11:57`) | `0x19040000` / `v0.4.1` | 1920×960 (233,348 B) | D1=1, dann CP1: beide Modelle Q1=1, G1..G6=101010 |
| `03_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-07 21:56:55 (Build `2026-12-07 15:11:57`) | `0x19040000` / `v0.4.1` | 1920×960 (254,584 B) | Einzelschritt: G=101001, naechster Schritt schaltet G5 |
| `04_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-07 21:56:57 (Build `2026-12-07 15:11:57`) | `0x19040000` / `v0.4.1` | 1920×960 (255,456 B) | Rennen D1+CP1 in einem Zugriff: Ausgangs-Latch schwingt (osc_flag) |
| `05_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-07 21:56:59 (Build `2026-12-07 15:11:57`) | `0x19040000` / `v0.4.1` | 1920×960 (259,245 B) | Sweep D->1, offset -4..+3: Gatter NNNNXAAA (Setup 1 Schritt, Hold 0) |
| `06_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-07 21:57:02 (Build `2026-12-07 15:11:57`) | `0x19040000` / `v0.4.1` | 1920×960 (284,786 B) | Metastabilitaet, Jitter p=1/4: 1000 Läufe bei Offset 0 · P(Q=1) = 0.688 · ungelöst: 0 · τ = 2.09 Schritte |
| `07_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-07 21:57:05 (Build `2026-12-07 15:11:57`) | `0x19040000` / `v0.4.1` | 1920×960 (291,026 B) | Kette FF1->FF2 nach zwei CP1-Pulsen: Q1=Q2=1, Ansicht FF2 |
| `08_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-07 21:57:08 (Build `2026-12-07 15:11:57`) | `0x19040000` / `v0.4.1` | 1920×960 (300,232 B) | Laufzeit 4, Traegheit: Sweep -16..+12 nur Offset 0 schwingt; 1000 Läufe bei Offset 0 · P(Q=1) = 0.540 · ungelöst: 0 · τ = 3.56 Schritte |
| `09_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-07 21:57:12 (Build `2026-12-07 15:11:57`) | `0x19040000` / `v0.4.1` | 1920×960 (303,480 B) | G4 steigend 1 / fallend 4: Rennfenster bei -3; 1000 Läufe bei Offset -3 · P(Q=1) = 0.336 · ungelöst: 0 · τ = 2.85 Schritte |
| `10_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-07 21:57:15 (Build `2026-12-07 15:11:57`) | `0x19040000` / `v0.4.1` | 1920×960 (299,759 B) | Unruhe-Profil G5 3/3: Profil: Wechsel G1…G6 1.6 1.2 2.1 2.1 1.0 0.9 · Eingangslatch ruhig nach 5.32, Ausgang +4.51 · G2 meist 0: P(Q=1) = 1 (n=475), sonst 0.373 (n=525) |
