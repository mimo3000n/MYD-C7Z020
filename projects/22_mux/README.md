# 22_mux — Multiplexer in fünf Schreibweisen (MYD-C7Z020-V2)

Erstes Grundbaustein-Projekt (Vorlage `99_bbtpl`): ein 2:1-Mux und ein 4:1-Mux, der 4:1-Mux viermal nebeneinander – verschachteltes `? :`, `case`, Index `d[sel]` und UND-ODER-Gatterform. Alle vier sind dieselbe Funktion, im Chip je eine LUT6, in der Simulation bei unbekanntem `sel` aber verschieden genau. Auf dem **MYIR MYD-C7Z020-V2** (`xc7z020clg400-1`, 100 MHz `FCLK_CLK0`, AXI4-Lite an `0x43C00000`) mit Web-Dashboard (`http://192.168.50.2:8080`) und Ausgängen auf PMOD J13 für den Logikanalysator.

![Dashboard: sel = 2 wählt d2](docs/images/02_22_mux.png)

## Verifizierte Kennzahlen (`HW 0x22010000` / `SW v0.1.0`, Vivado 2026.2)

Build `2026-12-09 18:34:11` (`USR_ACCESSE2` = `0x4E35288B`), PS7 aus `common/vivado/myir_ps7_preset.tcl`.

| Metrik | Wert | Details |
| :--- | :---: | :--- |
| **Takt (`clk_fpga_0`)** | `100.000 MHz` (`10.000 ns`) | |
| **Timing (Setup)** | `WNS = +2.240 ns` | längster Pfad im Gerüst: Bitverteilung des Auto-Zählers → `trig_r`, nicht im Kern |
| **Timing (Hold)** | `WHS = +0.022 ns` | |
| **Kern `u_core`** | 6 LUTs | `u_mux2` 1 × LUT3, `u_tern`/`u_case`/`u_idx`/`u_gate` je 1 × LUT6, `err` 1 × LUT4 – geprüft per `EXPECT_CELLS` |
| **Slice LUTs** | `863 / 53200` | Gerüst `axi_mux_0` 494 (davon 88 LUTRAM für die Event-FIFO), Rest AXI-Interconnect |
| **Slice Registers** | `841 / 106400` | Gerüst 382 (je Register in `build/ffs.rpt`), **0 FDCE**, nur synchrone Resets |
| **Latches** | keine | |
| **Simulation** | `512/512` Kern (alle 64 Kombinationen), `157/157` AXI | Gegenproben `BUG_CASE` 32, `BUG_IDX` 64 Fehler; Latch-Übung von Yosys erkannt; `test_sw.sh`: 36 Checks |
| **Board** | `ERR_CNT = 0` über ≈ 1,4 × 10⁹ Zählschritte | alle 64 Kombinationen mit 100 MHz, jede ≈ 21 Millionen Mal |

## Dokumentation

- [01 — Allgemeine Beschreibung](docs/01_allgemeine_beschreibung.md) (was ein Mux ist, die fünf Schreibweisen, LUT = Mux)
- [02 — Verilog Deep Dive & Register-Map](docs/02_verilog_deep_dive.md)
- [03 — Web-Dashboard & REST-API](docs/03_web_dashboard.md) (mit Screenshots)
- [04 — Build-, Deploy- & Test-Workflow](docs/04_workflow.md)
- [05 — `mux_core.v` Zeile für Zeile](docs/05_mux_core_zeile_fuer_zeile.md) (was jede Zeile tut, X-Verhalten, Alternativen, Lehren, Erweiterungen)
- [Bildliste](docs/images/README.md)

## Bekannte Grenzen

- Stufe 1: Die Gatterform verschmilzt im Chip zu einer LUT6, ein Hazard ist darin nicht messbar. Stufe 2 bringt den mux2 aus einzelnen Gatter-LUTs mit Konsensterm und Verzögerungskette für die Messung am DSLogic.
- Die Karte „Konfiguration / J13“ im Dashboard ist leer (Stufe 1 hat keine cfg-Felder).
