# 21_alu8_slice — 8-Bit-ALU aus zwei 4-Bit-Scheiben (MYD-C7Z020-V2)

8-Bit-ALU im Stil des **74181** (ALU-Scheibe) und **Am2901** (Schiebeverbindung zwischen Scheiben) auf dem **MYIR MYD-C7Z020-V2** (`xc7z020clg400-1`, 100 MHz `FCLK_CLK0`, AXI4-Lite an `0x43C00000`). Opcodes und Flags wie `04_alu_8bit`, dazu ein Selbsttest (BIST) auf derselben Kern-Instanz, der alle 2 097 152 Eingangsvektoren in ≈ 21 ms prüft, und ein Web-Dashboard (`http://192.168.50.2:8080`).

![Dashboard: FF+01, Übertrag durch beide Scheiben](docs/images/02_21_alu8_slice.png)

## Verifizierte Kennzahlen (`HW 0x21010000` / `SW v0.1.0`, Vivado 2026.2)

Build `2026-12-08 18:08:21` (`USR_ACCESSE2` = `0x46352215`), PS7 aus `common/vivado/myir_ps7_preset.tcl`.

| Metrik | Wert | Details |
| :--- | :---: | :--- |
| **Takt (`clk_fpga_0`)** | `100.000 MHz` (`10.000 ns`) | |
| **Timing (Setup)** | `WNS = +1.787 ns` | längster Pfad `u_st/t_a_reg` → Kern → `disp_flags_reg` (funktional ein Falschpfad, siehe [02](docs/02_verilog_deep_dive.md#timing)) |
| **Timing (Hold)** | `WHS = +0.036 ns` | |
| **Slice LUTs** | `1005 / 53200` (`1.89 %`) | `u_core` 51, `u_st` (inkl. `alu8_ref`) 186, `u_evt_log` 241, `u_evt_detect` 10, Rest AXI-Interconnect |
| **Slice Registers** | `1004 / 106400` (`0.94 %`) | **0 FDCE**, nur synchrone Resets; `CARRY4`: 68 |
| **Latches** | keine | |
| **Simulation** | `9/9` Scheibe, `38/38` Referenz vs. 04, `35/35` Verbund, `12/12` BIST, `86/86` AXI | jeweils alle Vektoren; `test_sw.sh`: 67 Checks + JS-Modell |
| **Board** | BIST alle 16 OPs: `PASS`, 0 Fehler, Signatur `0x4E254190` | = Simulation = Python = JS; Gegenprobe Maske `8421`, V stuck-at-1: 491 520 Fehler, genau wie vorhergesagt |

## Fünf Modelle, eine Signatur

Die MISR-Signatur `0x4E254190` über alle 2 M Wörter `{UPD, N Z C V, R}` liefern übereinstimmend: der Scheibenkern (`alu8_slice_core`), die flache Referenz (`alu8_ref`), die unveränderte ALU aus `04_alu_8bit`, das Python-Modell (`sw/alu_model.py`) und das JS-Modell der Web-UI. Weil die MISR linear über GF(2) ist, sagt das Backend Signatur und Fehlerzahl für **jede** OP-Maske und Stuck-at-Injektion aus Tabellen voraus, ohne die Vektoren nachzurechnen.

## Dokumentation

- [01 — Allgemeine Beschreibung](docs/01_allgemeine_beschreibung.md) (Opcodes, Flags, Abgleich mit 04 und 11)
- [02 — Verilog Deep Dive & AXI4-Lite Register-Map](docs/02_verilog_deep_dive.md)
- [03 — Web-Dashboard & REST-API](docs/03_web_dashboard.md) (mit Screenshots)
- [04 — Build-, Deploy- & Test-Workflow](docs/04_workflow.md)
- [05 — Kern und Scheibe Zeile für Zeile](docs/05_alu8_slice_core_zeile_fuer_zeile.md) (was jede Zeile tut und warum sie so geschrieben ist)
- [Bildliste](docs/images/README.md) · [RTL-Schematics](docs/schematics/)

## Bekannte Grenzen

- Stufe 1 ist ein **Verhaltensmodell**: Die Scheiben addieren mit `+`, Laufzeiten des Übertrags sind nicht sichtbar. Das Gattermodell (Ripple Schritt für Schritt) folgt in Stufe 2, Carry-Lookahead (74182) und Carry-Select in Stufe 3.
- Die Stuck-at-Injektion wirkt am Vergleichspunkt des BIST, nicht im Kern. Ein Fehler auf C4 (`inj_sel` 12) ist reserviert und kommt mit dem Gattermodell.
- Nach dem Einschalten steht ein Event im Log (Anzeige-Reset `Z=0` → erste Auswertung `00+00`, `Z=1`). Wird mit dem nächsten HW-Patch behoben.
