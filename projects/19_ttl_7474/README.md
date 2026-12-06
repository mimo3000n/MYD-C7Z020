# 19_ttl_7474 — 74x74 als 6-NAND-Gattermodell vs. Verhaltensmodell (MYD-C7Z020-V2)

*English version: [README.en.md](README.en.md)*

Interaktives FPGA-Projekt auf dem **MYIR MYD-C7Z020-V2** (`xc7z020clg400-1`, 100 MHz `FCLK_CLK0`, AXI4-Lite an `0x43C00000`): beide Hälften eines 74x74 je als **6-NAND-Gattermodell** (1 Gatterschritt = 10 ns) und als **Verhaltensmodell** mit Setup-/Hold-Fenster, nebeneinander auf denselben Eingängen. Setup, Hold, Laufzeit, Rennen und Metastabilität ergeben sich im Gattermodell aus der Struktur; mit zuschaltbarem Gatter-Jitter wird die Auflösezeit der Metastabilität messbar. Hardware-Event-Log aus `common/rtl/evt_log.v`, Web-Dashboard unter `http://192.168.50.2:8080`.

![Dashboard: Metastabilitäts-Statistik](docs/images/06_19_ttl_7474.png)

## Verifizierte Kennzahlen (`HW 0x19020000` / `SW v0.2.0`, Vivado 2026.2)

Build `2026-12-06 18:17:59` (`USR_ACCESSE2` = `0x3635247B`).

| Metrik | Wert | Details |
| :--- | :---: | :--- |
| **Takt (`clk_fpga_0`)** | `100.000 MHz` (`10.000 ns`) | 1 Gatterschritt = 1 Takt |
| **Timing (Setup)** | `WNS = +0.412 ns`, `TNS = 0.000 ns` | `0 / 3867` failing endpoints; kritischer Pfad über die Laufzeit-Konfiguration, siehe [02](docs/02_verilog_deep_dive.md#timing) |
| **Timing (Hold)** | `WHS = +0.031 ns`, `THS = 0.000 ns` | `0 / 3867` failing endpoints |
| **Pulse Width** | `WPWS = +3.750 ns`, `TPWS = 0.000 ns` | `0 / 1401` failing endpoints |
| **Slice LUTs** | `1416 / 53200` (`2.66 %`) | `1268` Logik, `148` LUT as Memory (Event-FIFO, `88` RAMD64E) |
| **Slice Registers** | `1248 / 106400` (`1.17 %`) | `1026` FDRE, `222` FDSE, **`0` FDCE/FDPE** |
| **Latches** | keine | `build.tcl` bricht bei Latch oder FDCE/FDPE ab |
| **Simulation** | `47/47` (`tb_ttl7474_nand`), `42/42` (`tb_ttl_7474`), `30/30` (`tb_axi_ttl_7474`) | `test_sw.sh`: 43 Prüfungen, dazu `hw_smoke.py` gegen das taktgenaue Mock |
| **Board** | `hw_smoke.sh`: `ALL_OK` | Setup/Hold-Tabelle des Gattermodells wie in der Simulation (Sweep D→1: `NNNNXAAA`, bei Laufzeit 4 `N×13 X×7 A×9` bzw. `N×16 X A×12`), 8 Live-Screenshots mit denselben Prüfungen wie im Mock |

Gegenüber Projekt 18 (`0x18050000`): +230 LUTs, +137 Register für 2 × 6 Gatterregister, 2 Verhaltensmodelle, xorshift64-Jitter, Einschwingzähler und Vergleich. Die einstellbare Laufzeit (`0x1902`) kostet weitere +427 LUTs und +230 Register: je Gatter ein 14-Bit-Schieberegister und ein 4-Bit-Zähler.

## Was das Projekt zeigt

| Effekt | Gattermodell (gemessen) |
| :--- | :--- |
| Laufzeit CP→Q | t_PLH = 2, t_PHL = 3 Gatterschritte (Asymmetrie wie im SN74LS74-Datenblatt) |
| Setup / Hold | Setup 1 Schritt für D = 1, 2 Schritte für D = 0; Hold 0 |
| Rennen | D im kritischen Schritt oder PRE_n/CLR_n gleichzeitig los: Ausgangs-Latch schwingt ohne Rauschen endlos |
| Metastabilität | mit Jitter exponentielles Ausklingen, τ = 2,1 … 8,6 Schritte je nach Rauschstärke, Minimum bei p = 1/4 |
| MTBF-Prinzip | bei p = 1/16 nach 64 Schritten 2 von 3000 ungelöst, erwartet n · e^(−64/τ) ≈ 1,1 … 1,8 |
| Transport vs. Trägheit | Laufzeit 1 … 15 Schritte: bei n = 4 schwingen mit Transport 7 Offsets, mit Trägheit nur einer; τ wächst mit Transport wie n^1,5, mit Trägheit wie √n (n = 8: 6,6 bzw. 0,7 Laufzeiten) |

Dazu zwei Erkenntnisse außerhalb des FPGA: D und CP in **einem** AXI-Schreibzugriff sind selbst ein Rennen, und `struct.pack_into` auf `/dev/mem` schreibt zuerst Nullen. Der zweite Punkt führte zur Korrektur von `common/py/fpga_common.DevMemRegFile` (32-Bit-`memoryview`).

## Dokumentation

- [01 — Allgemeine Beschreibung](docs/01_allgemeine_beschreibung.md) (6-NAND-Struktur, Messwerte, Metastabilität, Transport vs. Trägheit)
- [02 — Verilog Deep Dive & AXI4-Lite Register-Map](docs/02_verilog_deep_dive.md)
- [03 — Web-Dashboard & REST-API](docs/03_web_dashboard.md) (mit Screenshots)
- [04 — Build-, Deploy- & Test-Workflow](docs/04_workflow.md)
- [Bildtafeln](docs/19_ttl_7474_doku.md) (Erklärgrafiken, über `scripts/import_images.sh`, noch nicht eingespielt)
- [Bildliste](docs/images/README.md) · [RTL-Schematics](docs/schematics/)

## Bekannte Grenzen

- Alle Gatter haben **dieselbe** Laufzeit (1 … 15 Schritte), steigend und fallend gleich. Eigene Laufzeiten je Gatter und Flanke folgen in Stufe 2. Echte Gatter sind unterschiedlich schnell; die Ergebnisse sind qualitativ richtig, die Zahlen gelten in Gatterschritten, nicht in ns eines echten Chips.
- Metastabilität ist hier logisch (Schwingen im Einheitsverzögerungsmodell), nicht analog. Der Jitter kommt aus einem deterministischen xorshift64: Läufe sind reproduzierbar, Mock und Board liefern dieselben Folgen.
- Alle Eingänge kommen aus AXI-Registern im selben 100-MHz-Takt; der 2-FF-Synchronisierer am Eingang sorgt nur für gleiche Latenz. Echte asynchrone Eingänge kommen erst mit Phase 2.
- Der Stimulus-Generator wirkt nur auf FF1.

## Ausblick: Phase 2

Ein echter 74HC74 auf dem Steckbrett an PMOD J13: Das FPGA treibt D, CP, PRE_n und CLR_n gleichzeitig für Chip und Modell, der DSLogic U3Pro16 misst beide. Damit lassen sich t_PLH/t_PHL, Setup und Hold des realen Chips neben die Werte des Gattermodells stellen.
