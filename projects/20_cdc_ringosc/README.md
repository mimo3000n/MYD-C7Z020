# 20_cdc_ringosc — Ringoszillator, CDC-Abtastfenster, Jitter-RNG & Heizer-Versuch (MYD-C7Z020-V2)

*English version: [README.en.md](README.en.md)*

Ein Ringoszillator aus 15 LUTs ist auf dem **MYIR MYD-C7Z020-V2** (`xc7z020clg400-1`, AXI4-Lite an `0x43C00000`) die erste wirklich asynchrone Signalquelle: Alle PS-Takte stammen aus demselben Quarz, der Ring nur aus Laufzeiten in LUTs und Leitungen. Das Projekt misst damit, was Synchronisierer in der Praxis tun: Ringfrequenz und ihre Drift mit Chiptemperatur und VCCINT (XADC), Flanken hinter einem 2-FF-Synchronisierer inklusive Aliasing über 100 MHz, das **Abtastfenster zwischen zwei parallelen Synchronisierern** (Δt ≈ 92 ps) und einen Zufallsgenerator aus dem Jitter samt Statistik, die seine Grenzen zeigt. Web-Dashboard unter `http://192.168.50.2:8080`.

Seit HW 0x2003/0x2004 kommen ein zweiter, baugleicher Ring **REF** als Vergleich, ein **Heizer** aus 4 × 4096 Flipflops in vier Abständen zu den Ringen (dauernd oder periodisch) und **8 Logikanalysator-Ausgänge an PMOD J13** dazu. Damit zeigt das Projekt, wie stark ein Verbraucher die Logik in seiner Nähe über die Versorgung verlangsamt, und trennt per Lock-in Spannung und Wärme.

Angelegt mit `common/scripts/new_project.sh` aus `18_d_flipflop` (erster Nutzer des Generators), danach auf die Ringoszillator-Funktion umgebaut.

![Dashboard mit RNG-Sweep vom Board](docs/images/05_20_cdc_ringosc.png)

## Verifizierte Kennzahlen (`HW 0x20040000` / `SW v0.5.1`, Vivado 2026.2)

Build vom 04.12.2026 (`vivado.log` 23:54), PS7 aus `common/vivado/myir_ps7_preset.tcl`. Build-Prüfung:

~~~text
CHECK: WNS=1.644 ns WHS=0.025 ns Latches=0 FDCE/FDPE=0 Ring-LUTs=15 Ring-BUFG=1 REF-LUTs=15 REF-BUFG=1 LOC=30 Heiz-FF=16384 SRL=0
CHECK-HEAT: G0=4096FF@Y109-134 G1=4096FF@Y79-104 G2=4096FF@Y45-70 G3=4096FF@Y0-18
~~~

| Metrik | Wert | Details |
| :--- | :---: | :--- |
| **Takt (`clk_fpga_0`)** | `100.000 MHz` | DUT- und REF-Ring als eigene Taktgruppen (Nennperiode 5 ns, nur für ihre Teiler) |
| **Timing (Setup)** | `WNS = +1.644 ns` | 0 failing endpoints |
| **Timing (Hold)** | `WHS = +0.025 ns` | 0 failing endpoints |
| **Ringe** | 2 × 15 LUTs, 2 × 1 BUFG | alle 30 Ring-LUTs per `LOC` fest: DUT `SLICE_X80Y130–133`, REF `X80Y136–139` |
| **Heizer** | `16 384` FF in 4 Gruppen | Lage laut `CHECK-HEAT`; `build.tcl` prüft, dass keine Heiz-FFs in SRLs gelandet sind |
| **Latches / FDCE / FDPE** | `0 / 0 / 0` | `build.tcl` bricht sonst ab |
| **CDC** | `report_cdc`: Endpunkte *Waived* | gewollte A/B-Abtastung und `div_k`, siehe `vivado/constraints_impl.xdc` |
| **Simulation** | `33/33` (`tb_cdc_ringosc`), `89/89` (`tb_axi_cdc_ringosc`) | `test_sw.sh`: 1193 + 10 Checks |

Die Gesamtauslastung (LUTs, Register) steht nicht im `vivado.log`. Zum Vergleich der Stand ohne REF und Heizer (`0x20020001`): 818 LUTs, 998 Register, WNS +2,331 ns.

## Messergebnisse vom Board (03.12.2026)

Stand `0x20020001`, Ring noch frei platziert. Seit der festen Platzierung ab `0x20030000` läuft DUT mit ≈ 150,9 MHz (≈ 221 ps pro Stufe); die Werte unten gelten für die alte Lage.

| Größe | Wert | Bemerkung |
| :--- | :--- | :--- |
| Ringfrequenz | 108,40 … 108,63 MHz | ±50 ppm von Torzeit zu Torzeit, einzelne Einbrüche bis −900 ppm |
| Laufzeit pro Stufe | ≈ 307 ps | LUT + Leitung, 1 / (2 · 15 · f) |
| Abtastfenster Δt (A gegen B) | **92,5 ± 1 ps** | gleich bei k = 0, 1, 5 (3,4 … 108 M Flanken/s) |
| Aliasing bei k = 0 | 91,4 statt 108,6 M Flanken/s | Zählung = 2 · f<sub>s</sub> − f, auf 120 ppm bestätigt |
| 1 FF statt 2 FF | kein messbarer Unterschied | Metastabilität in 9 · 10⁸ Flanken nicht sichtbar |
| Temperaturkoeffizient | −560 … −1020 ppm/°C | Fit über nur 1–3,4 °C Spanne; langsames Erwärmen ohne Heizer am 05.12. ergab nur ≈ −85 ppm/°C (docs/01, Abschnitt 6.3) |
| RNG-Korrelation | +0,62 (10 ns) … ≈ 0 ab 82 µs | Übergang zwischen 20 und 80 µs Abtastabstand |
| Langzeitdrift | ≈ −1600 ppm in den ersten Minuten | weder Temperatur noch VCCINT, nach 15 min Pause keine Erholung |

## Messergebnisse mit REF, Heizer und Logikanalysator (04./05.12.2026)

Gemessen mit einem DSLogic U3Pro16 an J13 (Belegung in docs/01, Abschnitt 5.2). Messdaten und Auswertungen unter [docs/meas_2026-12](docs/meas_2026-12/README.md).

| Größe | Wert | Bemerkung |
| :--- | :--- | :--- |
| Synchronisierer von außen | 1 FF: 0/1 Pin-Takte, 2 FF: 1/2 | Grenze bei 0,2–0,3 T nach der Taktflanke, Metastabilität unsichtbar |
| Heizer alle Gruppen, Sprung DUT | −8154 ppm (nahe Platzierung) gegen −3806 ppm (fern) | XADC misst beide Male ≈ 2,6 mV Einbruch |
| lokaler Spannungsabfall | ≈ 2,2 mV zusätzlich am Ort der Ringe | IR-Drop im VCCINT-Netz des Chips, für den XADC unsichtbar |
| schneller Anteil je Gruppe | −3477 / −2390 / −1564 / −877 ppm (G0 … G3) | fällt mit dem Abstand, Gruppen überlagern sich linear (0,98) |
| Lock-in, Zeitkonstanten | τ₁ ≈ 25 ms, τ₂ ≈ 365 ms für alle Gruppen | der langsame Anteil wechselt mit dem Abstand das Vorzeichen (+158 … −351 ppm) |
| G0 über 0,67 / 2,68 / 10,7 s Periode | gleiche Amplituden, kein negativer Wärmeanteil | nahe der Heizgruppe hebt ein positiver Effekt die Erwärmung auf |
| DUT gegen REF | REF ≈ 6900 ppm schneller, DUT reagiert 10–19 % stärker | Fertigungsstreuung, nicht Ort |

## Funktionen

- **Ring:** 15 Invertierungen (`LUT2` als NAND mit Enable + 14 × `LUT1`), `DONT_TOUCH`, `ALLOW_COMBINATORIAL_LOOPS`, Ausgang über `BUFG` nur an den Teiler `ro_div`.
- **Frequenzzähler:** `ro/16` über 2-FF-Synchronisierer, Torzeit 1 s, Auflösung 16 Hz.
- **Messfenster:** `async_q = ro_div[k]` (k = 0 … 23) läuft durch zwei parallele Synchronisierer A und B. Gezählt werden Flanken (`CDC_CNT`, wahlweise hinter 1 oder 2 FF) und Takte mit A ≠ B (`DIS_CNT`).
- **RNG:** Rohbit alle 2<sup>exp</sup> Takte (exp = 0 … 15) aus `ro_div[0]`, Von-Neumann-Korrektur, `RNG_DATA`/`RNG_CNT`/`RNG_RAW`.
- **XADC:** Temperatur und VCCINT über den Linux-IIO-Treiber (`/sys/bus/iio/devices/iio:device0`), kein eigenes XADC im PL.
- **Event-Log:** Statuswort-Änderungen mit 10-ns-Zeitstempel (`common/rtl/evt_log.v`), optional mit dem Pegel des Synchronisierers.
- **REF-Ring (ab 0x2003):** baugleicher zweiter Ring direkt neben DUT. Beide werden in derselben Torzeit gezählt; f<sub>DUT</sub>/f<sub>REF</sub> ist frei vom Fehler des 100-MHz-Takts. REF läuft aus, im Messtor oder dauernd; DUT lässt sich außerhalb der Messtore parken (DC-Stress für einen BTI-Versuch).
- **Heizer (ab 0x2003):** 4 Gruppen zu je 4096 FF, die in jedem Takt kippen, jede Gruppe in einem eigenen Pblock in anderem Abstand zu den Ringen. Ab 0x2004 auch periodisch (Rechteck 21 ms … 42,9 s) als Lock-in-Referenz.
- **Logikanalysator-Ausgänge (ab 0x2003):** `la[7:0]` an J13: `async_q`, `sync_lvl`, Takt über `ODDR`, DUT/1024, REF/1024, Messtor, Heizphase, Messfenster.

## Grenzen

- Die Ringfrequenz ist bei jedem Build anders (Platzierung) und kann von Vivado nicht analysiert werden. Der Ring ist außerhalb des Teilers nur Datensignal.
- `DIS_CNT` misst den Laufzeitunterschied der beiden Abtastpfade, **nicht** das Metastabilitätsfenster selbst; das liegt um Größenordnungen darunter.
- Der RNG besteht nur einfache Tests (Bias, Korrelation, Läufe, χ²) und das erst ab ≈ 80 µs Abtastabstand (≈ 3000 Bit/s). Er ist kein kryptografischer Zufallsgenerator.
- Mock: Ring-, Drift- und RNG-Verhalten sind Modelle mit an die Board-Messung angepassten Parametern (siehe docs/03).
- Die Dashboard-Screenshots stammen noch von `0x20020001` / `v0.3.1` und zeigen die BTI-Leiste nicht.
- Der Heizer ändert Spannung und Temperatur zugleich. Welcher Vorgang hinter dem positiven langsamen Anteil nahe G0 steckt, ist eine Arbeitshypothese (docs/01, Abschnitt 6.2).

## Dokumentation

| Datei | Inhalt |
| :--- | :--- |
| [docs/01_allgemeine_beschreibung.md](docs/01_allgemeine_beschreibung.md) | Theorie und alle Messergebnisse |
| [docs/02_verilog_deep_dive.md](docs/02_verilog_deep_dive.md) | Module, Registerkarte, Constraints, Testbenches |
| [docs/03_web_dashboard.md](docs/03_web_dashboard.md) | Dashboard, Screenshots, REST-API, Mock |
| [docs/04_workflow.md](docs/04_workflow.md) | Abweichungen vom gemeinsamen Workflow |
| [docs/images/README.md](docs/images/README.md) | Screenshot-Protokoll (automatisch) |
| [docs/meas_2026-12/README.md](docs/meas_2026-12/README.md) | Messdaten Dezember 2026: Faltungen, Kurven, Grafiken |
