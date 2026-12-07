# Dashboard-Screenshots (`19_ttl_7474`)

Automatisch erzeugt und verifiziert über `common/scripts/make_screenshots_common.sh`.

| Datei | Quelle | Zeitpunkt | HW / SW | Auflösung & Größe | Ergebnis der Selbstprüfung |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `01_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-07 16:02:58 (Build `2026-12-07 15:11:57`) | `0x19040000` / `v0.4.0` | 1920×960 (215,181 B) | Ruhezustand FF1: G1..G6=011101, Q=0, beide Modelle gleich |
| `02_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-07 16:03:00 (Build `2026-12-07 15:11:57`) | `0x19040000` / `v0.4.0` | 1920×960 (232,754 B) | D1=1, dann CP1: beide Modelle Q1=1, G1..G6=101010 |
| `03_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-07 16:03:03 (Build `2026-12-07 15:11:57`) | `0x19040000` / `v0.4.0` | 1920×960 (253,639 B) | Einzelschritt: G=101001, naechster Schritt schaltet G5 |
| `04_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-07 16:03:05 (Build `2026-12-07 15:11:57`) | `0x19040000` / `v0.4.0` | 1920×960 (254,935 B) | Rennen D1+CP1 in einem Zugriff: Ausgangs-Latch schwingt (osc_flag) |
| `05_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-07 16:03:06 (Build `2026-12-07 15:11:57`) | `0x19040000` / `v0.4.0` | 1920×960 (259,078 B) | Sweep D->1, offset -4..+3: Gatter NNNNXAAA (Setup 1 Schritt, Hold 0) |
| `06_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-07 16:03:09 (Build `2026-12-07 15:11:57`) | `0x19040000` / `v0.4.0` | 1920×960 (289,445 B) | Metastabilitaet, Jitter p=1/4: 1000 Läufe bei Offset 0 · P(Q=1) = 0.681 · ungelöst: 0 · τ = 2.27 Schritte |
| `07_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-07 16:03:12 (Build `2026-12-07 15:11:57`) | `0x19040000` / `v0.4.0` | 1920×960 (289,299 B) | Kette FF1->FF2 nach zwei CP1-Pulsen: Q1=Q2=1, Ansicht FF2 |
| `08_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-07 16:03:16 (Build `2026-12-07 15:11:57`) | `0x19040000` / `v0.4.0` | 1920×960 (300,810 B) | Laufzeit 4, Traegheit: Sweep -16..+12 nur Offset 0 schwingt; 1000 Läufe bei Offset 0 · P(Q=1) = 0.531 · ungelöst: 0 · τ = 3.65 Schritte |
| `09_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-07 16:03:19 (Build `2026-12-07 15:11:57`) | `0x19040000` / `v0.4.0` | 1920×960 (296,246 B) | G4 steigend 1 / fallend 4: Rennfenster bei -3; 1000 Läufe bei Offset -3 · P(Q=1) = 0.302 · ungelöst: 0 · τ = 2.62 Schritte |
| `10_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-07 16:03:23 (Build `2026-12-07 15:11:57`) | `0x19040000` / `v0.4.0` | 1920×960 (298,175 B) | Unruhe-Profil G5 3/3: Profil: Wechsel G1…G6 1.6 1.3 2.3 2.3 1.1 0.9 · Eingangslatch ruhig nach 5.46, Ausgang +4.48 · G2 meist 0: P(Q=1) = 1 (n=475), sonst 0.425 (n=525) |
