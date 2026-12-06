# 20_cdc_ringosc — Web-Dashboard

*English version: [en/03_web_dashboard.md](en/03_web_dashboard.md)*

## 1. Architektur

| Teil | Datei | Aufgabe |
| :--- | :--- | :--- |
| Backend | `sw/cdc_ringosc_web.py` | Register über `/dev/mem`, XADC über Linux-IIO, Auswertung (Aliasing, Δt, Drift-Fit, RNG-Statistik), Verlauf im Speicher, HTTP über `common/py/web_base.py` |
| Hintergrund | `EventPoller` (25 ms) | Event-FIFO leeren, RNG-Wörter sammeln (nur wenn ≥ 32 neue Bits), alle 0,25 s Frequenz und Fensterergebnis erfassen, Schritte der Heizgruppen-Sequenz schalten; nach `soft_reset` startet die Zeitbasis neu (`reset_time()`) |
| Dashboard | `sw/web_ui/index.html` | eine Datei, eigene Canvas-Diagramme, keine externen Bibliotheken (Board offline) |
| Mock | `--mock` | Verhaltensmodell der Register mit virtueller Zeit (siehe Abschnitt 4) |

Abfragen: `/api/status` alle 0,5 s, `/api/history` alle 2 s, `/api/events` alle 1 s, `/api/rng` alle 2 s (nur bei RNG an). **Freeze** hält die Anzeige an, die Hardware läuft weiter.

## 2. Aufbau der Seite

| Feld | Inhalt | Bedienung |
| :--- | :--- | :--- |
| Ringfrequenz & Chiptemperatur | Abweichung in ppm um den Median (blau), Temperatur (orange), Einbrüche < −400 ppm gegen den gleitenden Median (rot). Kennzahlen: Frequenz, Laufzeit/Stufe, Temperatur, VCCINT, Tempco aus dem Fit, Zahl der Einbrüche | Ring an/aus, Teiler k (mit Flankenrate und Aliasing-Hinweis), 2 FF / 1 FF, Verlauf leeren |
| Abtastfenster Δt | großes Δt ± Fehler des letzten Fensters; Tabelle: Start, k, FF, Flanken/s, gezählt, erwartet, Abweichung, uneinig, Δt, Temperatur. Aliasing-Zeilen gelb | Fensterlänge, Fenster starten, Serie k = 0 … 5 |
| Jitter-RNG | Korrelation benachbarter Bits (blau) und Ausbeute (violett gestrichelt) über dem Abtastabstand, grünes Band ±2/√n. Kennzahlen: Einsen, Korrelation, max. Autokorrelation mit Abstand, Läufe/erwartet, Ausbeute, Bits/s, letzte Wörter | RNG an/aus, Abtastabstand, Sweep (1/4/8/20 s je Punkt, exp 0, 2, 4, 6, 8–15) |
| Hardware-Event-Log | letzte 60 Einträge mit Zeit, Abstand und Flags RO, WIN, DONE, 1FF, FV, RNG, DIS, LVL; overflow/dropped; Registerzeile | Pegel loggen, Log leeren, Zähler löschen |
| BTI-Leiste (ab SW 0.4.0, unter dem Kopf) | Heizgruppen G0–G3, REF-Modus, DUT parken, Messtor, Rücklesen von CTRL2 (gelb „extern geändert“, wenn z. B. ein Skript schreibt), DUT−REF in ppm live; ab SW 0.5.0 „Heizen: dauernd / periodisch 21 ms … 42,9 s“ und die Periode im Heizer-Pill | Knopf „Gruppen-Sequenz“: Basis, G0, Pause, … G3, Pause, alle, Pause mit einstellbarer Dauer je Abschnitt; das Backend schaltet und protokolliert die Schritte |

## 3. Screenshots (`HW 0x20020001` / `SW v0.3.1`, Board)

Die Aufnahmen stammen von vor der BTI-Erweiterung und zeigen die BTI-Leiste noch nicht. Neue Aufnahmen brauchen den Bitstream von 20 auf dem Board.

Erzeugt mit `./scripts/make_screenshots.sh --live`, jede Aufnahme prüft ihren Inhalt selbst (`scripts/screenshot_hook.py`).

| Bild | Zustand | Selbstprüfung (live) |
| :--- | :--- | :--- |
| `01_20_cdc_ringosc.png` | Übersicht, Ring an, k = 5, RNG exp 13 | Ring 108,3972 MHz, 49,83 °C, 66 Punkte |
| `02_20_cdc_ringosc.png` | ein Fenster k = 1, 2 s | Δt 91,64 ps, Zählung −39 ppm |
| `03_20_cdc_ringosc.png` | Serie k = 0 … 5 | Aliasing nur bei k = 0, Δt 92,18 ± 0,52 ps |
| `04_20_cdc_ringosc.png` | Drift (live ohne Heizung) | −1024 ppm/°C über 86 Punkte, ΔT nur 1,11 °C |
| `05_20_cdc_ringosc.png` | RNG-Sweep, 8 s je Punkt | +0,62 (exp 0) … +0,02 (exp 15), siehe docs/01 Abschnitt 4 |
| `06_20_cdc_ringosc.png` | Event-Log mit Pegel bei k = 20 | 60 Zeilen mit LVL-Wechseln |

![Übersicht](images/01_20_cdc_ringosc.png)
![Serie k = 0 … 5](images/03_20_cdc_ringosc.png)

Im Mock (`--mock`, CI) prüfen die Validatoren zusätzlich Werte: Tempco −480 … −320 ppm/°C nach der simulierten Heizrampe, RNG-Korrelation > 0,4 bei exp 0 und < 0,1 bei exp 15.

## 4. Mock und seine Grenzen

| Größe | Modell | Herkunft |
| :--- | :--- | :--- |
| Frequenz | 108,6 MHz bei 50 °C, −400 ppm/°C, +150 ppm/mV, 20 ppm Rauschen je Torzeit | Frequenz vom Board, Koeffizienten **angenommen** |
| Torzeit | festes 1-s-Raster ab Reset, Wert anteilig zur Ein-Zeit des Rings, `freq_valid` bleibt gesetzt | wie RTL |
| Messfenster | erwartete Zählung inkl. Aliasing, Δt = 92,5 ps | vom Board |
| RNG | Phase von ro/2 läuft je Abtastung um f · T<sub>s</sub> weiter, plus 100 ppm Frequenzrauschen je Intervall, Von Neumann wie RTL | Rauschparameter an die Board-Kurve angepasst |
| Temperatur | Ziel über `/api/mock`, Zeitkonstante 20 s | – |
| Pegel im Event-Log | nur zu den Lesezeitpunkten (≈ 25 ms), nicht an den echten Flanken | Vereinfachung |
| REF | +7300 ppm gegen DUT | vom Board (04.12.2026) |
| Heizer | −0,625 mV VCCINT je Gruppe, +0,5 °C je Gruppe | Spannung vom Board, Temperatur **angenommen** |

`/api/mock` (nur mit `--mock`) setzt Zieltemperatur und VCCINT und stellt die virtuelle Zeit vor (`skip_s`). So laufen `test_sw.sh` und die Mock-Screenshots ohne Wartezeiten.

## 5. REST-API

| Methode | Pfad | Inhalt |
| :--- | :--- | :--- |
| GET | `/api/status` | Version, Build, alle Register dekodiert, `ro_hz`, `stage_delay_ps`, `async_toggle_hz`, `aliasing`, `temp_c`, `vccint_v`, `last_window`, `drift` |
| GET | `/api/events?since=ID&limit=N` | Event-Log mit dekodierten Flags, `overflow`, `dropped` |
| POST | `/api/ctrl` | `ro_en`, `one_ff`, `div_k` (0–23), `rng_en`, `rng_exp` (0–15), `log_lvl`, `clear`, `soft_reset`, `clear_events` |
| POST | `/api/window` | `ms` (1–65535), startet ein Messfenster (Ring muss an sein) |
| POST | `/api/history` | `n` (Punkte), `clear` (`1` alles, `"freq"` nur Frequenz, `"windows"` nur Fenster) → Frequenzverlauf, Fenster, Drift-Fit |
| POST | `/api/rng` | `clear` → Statistik über die gesammelten Bits, `raw`, `cnt`, `yield` |
| POST | `/api/ctrl2` | ab HW 0x2003: `heat_en` (0–15), `ref_mode` (`off`/`burst`/`cont`), `dut_dc`, `meas_exp` (0–15), ab HW 0x2004 `heat_per` (0–12); gesperrt, solange die Gruppen-Sequenz läuft |
| POST | `/api/heatseq` | `dwell_s` (1–60, Standard 5) startet die Gruppen-Sequenz mit REF dauernd, `stop` bricht ab; heizt immer dauernd (`heat_per` = 0) |
| POST | `/api/mock` | nur Mock: `temp_c`, `vccint_v`, `skip_s` |

Ungültige Werte liefern HTTP 400 mit Fehlertext.

## 6. Tests (`scripts/test_sw.sh`)

- **A:** reine Auswertung, mit den Board-Messwerten vom 03.12.2026 als Regression (Δt 91–93,5 ps, Zählung < 300 ppm neben der Erwartung, Aliasing nur bei k = 0), Drift-Fit, RNG-Statistik.
- **B:** Backend im Mock über HTTP: alle Routen, Fehlerfälle, Fenster, k-Serie mit Aliasing, Temperaturrampe → Tempco, RNG-Verlauf wie am Board, Event-Log.
- Regressionen aus der Inbetriebnahme: **B25** (kein angeschnittenes Torfenster nach Ring-Pause), **B27** (kein verlorenes Fenster bei schneller Folge). Beide mit Gegenprobe: Mit dem alten Code schlagen sie fehl.
- **CALC:** die Rechenfunktionen im Dashboard (`// CALC-BEGIN` … `// CALC-END`) per Node gegen die Python-Auswertung.
- **C (ab SW 0.4.0):** BTI-Leiste und Heizer im Mock: CTRL2 feldweise, Gruppen-Sequenz, DUT−REF, periodisches Heizen. Stand SW 0.5.1: `SW_TEST_OK (1193 Checks)`, `CALC_OK (10 Checks)`.
