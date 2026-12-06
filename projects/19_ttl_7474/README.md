# 19_ttl_7474 — 74x74 als 6-NAND-Gattermodell vs. Verhaltensmodell (MYD-C7Z020-V2)

*English version: [README.en.md](README.en.md)*

Interaktives FPGA-Projekt auf dem **MYIR MYD-C7Z020-V2** (`xc7z020clg400-1`, 100 MHz `FCLK_CLK0`, AXI4-Lite an `0x43C00000`): beide Hälften eines 74x74 je als **6-NAND-Gattermodell** (1 Gatterschritt = 10 ns) und als **Verhaltensmodell** mit Setup-/Hold-Fenster, nebeneinander auf denselben Eingängen. Setup, Hold, Laufzeit, Rennen und Metastabilität ergeben sich im Gattermodell aus der Struktur; mit zuschaltbarem Gatter-Jitter wird die Auflösezeit der Metastabilität messbar. Hardware-Event-Log aus `common/rtl/evt_log.v`, Web-Dashboard unter `http://192.168.50.2:8080`.

![Dashboard: Metastabilitäts-Statistik](docs/images/06_19_ttl_7474.png)

## Verifizierte Kennzahlen (`HW 0x19010000` / `SW v0.1.0`, Vivado 2026.2)

Build `2026-12-05 23:11:15` (`USR_ACCESSE2` = `0x2E3572CF`).

| Metrik | Wert | Details |
| :--- | :---: | :--- |
| **Takt (`clk_fpga_0`)** | `100.000 MHz` (`10.000 ns`) | 1 Gatterschritt = 1 Takt |
| **Timing (Setup)** | `WNS = +2.467 ns`, `TNS = 0.000 ns` | `0 / 3181` failing endpoints |
| **Timing (Hold)** | `WHS = +0.034 ns`, `THS = 0.000 ns` | `0 / 3181` failing endpoints |
| **Pulse Width** | `WPWS = +3.750 ns`, `TPWS = 0.000 ns` | `0 / 1171` failing endpoints |
| **Slice LUTs** | `989 / 53200` (`1.86 %`) | `841` Logik, `148` LUT as Memory (Event-FIFO, `88` RAMD64E) |
| **Slice Registers** | `1018 / 106400` (`0.96 %`) | `909` FDRE, `109` FDSE, **`0` FDCE/FDPE** |
| **Latches** | keine | `build.tcl` bricht bei Latch oder FDCE/FDPE ab |
| **Simulation** | `29/29` (`tb_ttl7474_nand`), `31/31` (`tb_ttl_7474`), `24/24` (`tb_axi_ttl_7474`) | `test_sw.sh`: 35 Prüfungen, dazu `hw_smoke.py` gegen das taktgenaue Mock |
| **Board** | `hw_smoke.sh`: `ALL_OK` | Setup/Hold-Tabelle des Gattermodells wie in der Simulation (Sweep D→1: `NNNNXAAA`), 7 Live-Screenshots mit denselben Prüfungen wie im Mock |

Gegenüber Projekt 18 (`0x18050000`): +230 LUTs, +137 Register für 2 × 6 Gatterregister, 2 Verhaltensmodelle, xorshift64-Jitter, Einschwingzähler und Vergleich.

## Was das Projekt zeigt

| Effekt | Gattermodell (gemessen) |
| :--- | :--- |
| Laufzeit CP→Q | t_PLH = 2, t_PHL = 3 Gatterschritte (Asymmetrie wie im SN74LS74-Datenblatt) |
| Setup / Hold | Setup 1 Schritt für D = 1, 2 Schritte für D = 0; Hold 0 |
| Rennen | D im kritischen Schritt oder PRE_n/CLR_n gleichzeitig los: Ausgangs-Latch schwingt ohne Rauschen endlos |
| Metastabilität | mit Jitter exponentielles Ausklingen, τ = 2,1 … 8,6 Schritte je nach Rauschstärke, Minimum bei p = 1/4 |
| MTBF-Prinzip | bei p = 1/16 nach 64 Schritten 2 von 3000 ungelöst, erwartet n · e^(−64/τ) ≈ 1,1 … 1,8 |

Dazu zwei Erkenntnisse außerhalb des FPGA: D und CP in **einem** AXI-Schreibzugriff sind selbst ein Rennen, und `struct.pack_into` auf `/dev/mem` schreibt zuerst Nullen. Der zweite Punkt führte zur Korrektur von `common/py/fpga_common.DevMemRegFile` (32-Bit-`memoryview`).

## Dokumentation

- [01 — Allgemeine Beschreibung](docs/01_allgemeine_beschreibung.md) (6-NAND-Struktur, Messwerte, Metastabilität)
- [02 — Verilog Deep Dive & AXI4-Lite Register-Map](docs/02_verilog_deep_dive.md)
- [03 — Web-Dashboard & REST-API](docs/03_web_dashboard.md) (mit Screenshots)
- [04 — Build-, Deploy- & Test-Workflow](docs/04_workflow.md)
- [Bildtafeln](docs/19_ttl_7474_doku.md) (Erklärgrafiken, über `scripts/import_images.sh`, noch nicht eingespielt)
- [Bildliste](docs/images/README.md) · [RTL-Schematics](docs/schematics/)

## Bekannte Grenzen

- Das Gattermodell hat **eine** Laufzeit für alle Gatter (1 Takt). Echte Gatter sind unterschiedlich schnell; die Ergebnisse sind qualitativ richtig, die Zahlen gelten in Gatterschritten, nicht in ns eines echten Chips.
- Metastabilität ist hier logisch (Schwingen im Einheitsverzögerungsmodell), nicht analog. Der Jitter kommt aus einem deterministischen xorshift64: Läufe sind reproduzierbar, Mock und Board liefern dieselben Folgen.
- Alle Eingänge kommen aus AXI-Registern im selben 100-MHz-Takt; der 2-FF-Synchronisierer am Eingang sorgt nur für gleiche Latenz. Echte asynchrone Eingänge kommen erst mit Phase 2.
- Der Stimulus-Generator wirkt nur auf FF1.

## Ausblick: Phase 2

Ein echter 74HC74 auf dem Steckbrett an PMOD J13: Das FPGA treibt D, CP, PRE_n und CLR_n gleichzeitig für Chip und Modell, der DSLogic U3Pro16 misst beide. Damit lassen sich t_PLH/t_PHL, Setup und Hold des realen Chips neben die Werte des Gattermodells stellen.
