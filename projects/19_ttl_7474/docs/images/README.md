# Dashboard-Screenshots (`19_ttl_7474`)

Automatisch erzeugt und verifiziert über `common/scripts/make_screenshots_common.sh`.

| Datei | Quelle | Zeitpunkt | HW / SW | Auflösung & Größe | Ergebnis der Selbstprüfung |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `01_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-06 18:52:23 (Build `2026-12-06 18:17:59`) | `0x19020000` / `v0.2.0` | 1920×960 (215,199 B) | Ruhezustand FF1: G1..G6=011101, Q=0, beide Modelle gleich |
| `02_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-06 18:52:25 (Build `2026-12-06 18:17:59`) | `0x19020000` / `v0.2.0` | 1920×960 (233,373 B) | D1=1, dann CP1: beide Modelle Q1=1, G1..G6=101010 |
| `03_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-06 18:52:28 (Build `2026-12-06 18:17:59`) | `0x19020000` / `v0.2.0` | 1920×960 (253,429 B) | Einzelschritt: G=101001, naechster Schritt schaltet G5 |
| `04_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-06 18:52:30 (Build `2026-12-06 18:17:59`) | `0x19020000` / `v0.2.0` | 1920×960 (258,561 B) | Rennen D1+CP1 in einem Zugriff: Ausgangs-Latch schwingt (osc_flag) |
| `05_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-06 18:52:31 (Build `2026-12-06 18:17:59`) | `0x19020000` / `v0.2.0` | 1920×960 (259,143 B) | Sweep D->1, offset -4..+3: Gatter NNNNXAAA (Setup 1 Schritt, Hold 0) |
| `06_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-06 18:52:34 (Build `2026-12-06 18:17:59`) | `0x19020000` / `v0.2.0` | 1920×960 (284,645 B) | Metastabilitaet, Jitter p=1/4: 1000 Läufe · P(Q=1) = 0.712 · ungelöst: 0 · τ = 2.30 Schritte |
| `07_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-06 18:52:37 (Build `2026-12-06 18:17:59`) | `0x19020000` / `v0.2.0` | 1920×960 (281,373 B) | Kette FF1->FF2 nach zwei CP1-Pulsen: Q1=Q2=1, Ansicht FF2 |
| `08_19_ttl_7474.png` | `live` (`http://192.168.50.2:8080`) | 2026-12-06 18:52:41 (Build `2026-12-06 18:17:59`) | `0x19020000` / `v0.2.0` | 1920×960 (294,332 B) | Laufzeit 4, Traegheit: Sweep -16..+12 nur Offset 0 schwingt; 1000 Läufe · P(Q=1) = 0.501 · ungelöst: 0 · τ = 3.75 Schritte |
