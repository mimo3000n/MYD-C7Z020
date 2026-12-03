# 20_cdc_ringosc — Ringoszillator, CDC-Abtastfenster & Jitter-RNG (MYD-C7Z020-V2)

Ein Ringoszillator aus 15 LUTs ist auf dem **MYIR MYD-C7Z020-V2** (`xc7z020clg400-1`, AXI4-Lite an `0x43C00000`) die erste wirklich asynchrone Signalquelle: Alle PS-Takte stammen aus demselben Quarz, der Ring nur aus Laufzeiten in LUTs und Leitungen. Das Projekt misst damit, was Synchronisierer in der Praxis tun: Ringfrequenz und ihre Drift mit Chiptemperatur und VCCINT (XADC), Flanken hinter einem 2-FF-Synchronisierer inklusive Aliasing über 100 MHz, das **Abtastfenster zwischen zwei parallelen Synchronisierern** (Δt ≈ 92 ps) und einen Zufallsgenerator aus dem Jitter samt Statistik, die seine Grenzen zeigt. Web-Dashboard unter `http://192.168.50.2:8080`.

Angelegt mit `common/scripts/new_project.sh` aus `18_d_flipflop` (erster Nutzer des Generators), danach auf die Ringoszillator-Funktion umgebaut.

![Dashboard mit RNG-Sweep vom Board](docs/images/05_20_cdc_ringosc.png)

## Verifizierte Kennzahlen (`HW 0x20020001` / `SW v0.3.1`, Vivado 2026.2)

Build `2026-12-03 16:08:18` (`USR_ACCESSE2` = `0x1E350212`), PS7 aus `common/vivado/myir_ps7_preset.tcl`.

| Metrik | Wert | Details |
| :--- | :---: | :--- |
| **Takt (`clk_fpga_0`)** | `100.000 MHz` | Ring als zweite Taktgruppe `ro_clk` (Nennperiode 5 ns, nur für den Teiler) |
| **Timing (Setup)** | `WNS = +2.331 ns`, `TNS = 0.000 ns` | `0 / 3054` failing endpoints |
| **Timing (Hold)** | `WHS = +0.037 ns`, `THS = 0.000 ns` | knappster Pfad wie in 18 am LUTRAM des Event-FIFOs |
| **Pulse Width** | `WPWS = +2.000 ns` | durch die 5-ns-Nennperiode von `ro_clk` |
| **Slice LUTs** | `818 / 53200` (`1.54 %`) | davon `140` LUT as Memory (Event-FIFO), 15 im Ring |
| **Slice Registers** | `998 / 106400` (`0.94 %`) | `970` FDRE, `28` FDSE, **kein** FDCE/FDPE |
| **Latches** | keine | |
| **BUFG** | `2` | `clk_fpga_0` und Ringausgang |
| **CDC** | `report_cdc`: 2 Endpunkte *Waived* | gewollte A/B-Abtastung und `div_k`, siehe `vivado/constraints_impl.xdc` |
| **Simulation** | `23/23` (`tb_cdc_ringosc`), `51/51` (`tb_axi_cdc_ringosc`) | `test_sw.sh` grün (1081 + 10 Checks) |

## Messergebnisse vom Board (03.12.2026)

| Größe | Wert | Bemerkung |
| :--- | :--- | :--- |
| Ringfrequenz | 108,40 … 108,63 MHz | ±50 ppm von Torzeit zu Torzeit, einzelne Einbrüche bis −900 ppm |
| Laufzeit pro Stufe | ≈ 307 ps | LUT + Leitung, 1 / (2 · 15 · f) |
| Abtastfenster Δt (A gegen B) | **92,5 ± 1 ps** | gleich bei k = 0, 1, 5 (3,4 … 108 M Flanken/s) |
| Aliasing bei k = 0 | 91,4 statt 108,6 M Flanken/s | Zählung = 2 · f<sub>s</sub> − f, auf 120 ppm bestätigt |
| 1 FF statt 2 FF | kein messbarer Unterschied | Metastabilität in 9 · 10⁸ Flanken nicht sichtbar |
| Temperaturkoeffizient | −560 … −1020 ppm/°C | Fit über nur 1–3,4 °C Spanne, noch unsicher |
| RNG-Korrelation | +0,62 (10 ns) … ≈ 0 ab 82 µs | Übergang zwischen 20 und 80 µs Abtastabstand |
| Langzeitdrift | ≈ −1600 ppm in den ersten Minuten | weder Temperatur noch VCCINT, nach 15 min Pause keine Erholung |

## Funktionen

- **Ring:** 15 Invertierungen (`LUT2` als NAND mit Enable + 14 × `LUT1`), `DONT_TOUCH`, `ALLOW_COMBINATORIAL_LOOPS`, Ausgang über `BUFG` nur an den Teiler `ro_div`.
- **Frequenzzähler:** `ro/16` über 2-FF-Synchronisierer, Torzeit 1 s, Auflösung 16 Hz.
- **Messfenster:** `async_q = ro_div[k]` (k = 0 … 23) läuft durch zwei parallele Synchronisierer A und B. Gezählt werden Flanken (`CDC_CNT`, wahlweise hinter 1 oder 2 FF) und Takte mit A ≠ B (`DIS_CNT`).
- **RNG:** Rohbit alle 2<sup>exp</sup> Takte (exp = 0 … 15) aus `ro_div[0]`, Von-Neumann-Korrektur, `RNG_DATA`/`RNG_CNT`/`RNG_RAW`.
- **XADC:** Temperatur und VCCINT über den Linux-IIO-Treiber (`/sys/bus/iio/devices/iio:device0`), kein eigenes XADC im PL.
- **Event-Log:** Statuswort-Änderungen mit 10-ns-Zeitstempel (`common/rtl/evt_log.v`), optional mit dem Pegel des Synchronisierers.

## Grenzen

- Die Ringfrequenz ist bei jedem Build anders (Platzierung) und kann von Vivado nicht analysiert werden. Der Ring ist außerhalb des Teilers nur Datensignal.
- `DIS_CNT` misst den Laufzeitunterschied der beiden Abtastpfade, **nicht** das Metastabilitätsfenster selbst; das liegt um Größenordnungen darunter.
- Der RNG besteht nur einfache Tests (Bias, Korrelation, Läufe, χ²) und das erst ab ≈ 80 µs Abtastabstand (≈ 3000 Bit/s). Er ist kein kryptografischer Zufallsgenerator.
- Mock: Ring-, Drift- und RNG-Verhalten sind Modelle mit an die Board-Messung angepassten Parametern (siehe docs/03).

## Dokumentation

| Datei | Inhalt |
| :--- | :--- |
| [docs/01_allgemeine_beschreibung.md](docs/01_allgemeine_beschreibung.md) | Theorie und alle Messergebnisse |
| [docs/02_verilog_deep_dive.md](docs/02_verilog_deep_dive.md) | Module, Registerkarte, Constraints, Testbenches |
| [docs/03_web_dashboard.md](docs/03_web_dashboard.md) | Dashboard, Screenshots, REST-API, Mock |
| [docs/04_workflow.md](docs/04_workflow.md) | Abweichungen vom gemeinsamen Workflow |
| [docs/images/README.md](docs/images/README.md) | Screenshot-Protokoll (automatisch) |
