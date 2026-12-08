# Dashboard-Screenshots (`19_ttl_7474`)

Automatisch erzeugt und verifiziert über `common/scripts/make_screenshots_common.sh`.

| Datei | Quelle | Zeitpunkt | HW / SW | Auflösung & Größe | Ergebnis der Selbstprüfung |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `01_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-08 11:51:40 (Build `2026-12-07 15:11:57`) | `0x19040000` / `v0.4.2` | 1920×960 (245,443 B) | Ruhezustand FF1: G1..G6=011101, Q=0, beide Modelle gleich; je Gatter aus (1/1, abgeblendet) |
| `02_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-08 11:51:42 (Build `2026-12-07 15:11:57`) | `0x19040000` / `v0.4.2` | 1920×960 (252,943 B) | D1=1, dann CP1: beide Modelle Q1=1, G1..G6=101010 |
| `03_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-08 11:51:45 (Build `2026-12-07 15:11:57`) | `0x19040000` / `v0.4.2` | 1920×960 (257,365 B) | Einzelschritt: G=101001, naechster Schritt schaltet G5 |
| `04_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-08 11:51:47 (Build `2026-12-07 15:11:57`) | `0x19040000` / `v0.4.2` | 1920×960 (258,166 B) | Rennen D1+CP1 in einem Zugriff: Ausgangs-Latch schwingt (osc_flag) |
| `05_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-08 11:51:48 (Build `2026-12-07 15:11:57`) | `0x19040000` / `v0.4.2` | 1920×960 (261,754 B) | Sweep D->1, offset -4..+3: Gatter NNNNXAAA (Setup 1 Schritt, Hold 0) |
| `06_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-08 11:51:51 (Build `2026-12-07 15:11:57`) | `0x19040000` / `v0.4.2` | 1920×960 (288,114 B) | Metastabilitaet, Jitter p=1/4: 1000 Läufe bei Offset 0 · P(Q=1) = 0.668 · ungelöst: 0 · τ = 2.33 Schritte |
| `07_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-08 11:51:54 (Build `2026-12-07 15:11:57`) | `0x19040000` / `v0.4.2` | 1920×960 (284,755 B) | Kette FF1->FF2 nach zwei CP1-Pulsen: Q1=Q2=1, Ansicht FF2 |
| `08_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-08 11:51:57 (Build `2026-12-07 15:11:57`) | `0x19040000` / `v0.4.2` | 1920×960 (293,898 B) | Laufzeit 4, Traegheit: Sweep -16..+12 nur Offset 0 schwingt; 1000 Läufe bei Offset 0 · P(Q=1) = 0.508 · ungelöst: 0 · τ = 3.60 Schritte |
| `09_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-08 11:52:00 (Build `2026-12-07 15:11:57`) | `0x19040000` / `v0.4.2` | 1920×960 (300,034 B) | G4 steigend 1 / fallend 4: Rennfenster bei -3; 1000 Läufe bei Offset -3 · P(Q=1) = 0.321 · ungelöst: 0 · τ = 2.83 Schritte |
| `10_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-08 11:52:03 (Build `2026-12-07 15:11:57`) | `0x19040000` / `v0.4.2` | 1920×960 (306,075 B) | Unruhe-Profil G5 3/3: Profil: Wechsel G1…G6 1.7 1.3 2.3 2.3 1.1 0.9 · Eingangslatch ruhig nach 5.45, Ausgang +4.53 · G2 meist 0: P(Q=1) = 1 (n=485), sonst 0.396 (n=515) |
