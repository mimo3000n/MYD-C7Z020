# 22_mux — Verilog Deep Dive & AXI4-Lite Register-Map

## Modul-Hierarchie

~~~
design_1_wrapper
 └─ axi_mux_0 (axi_mux)              Gerüst aus 99_bbtpl: AXI4-Lite, Auto-Zähler, Event-Log, J13
     ├─ u_core (mux_core)             Lernkern, keep_hierarchy im Gerüst
     │   ├─ u_mux2 (mux2)             1 × LUT3
     │   ├─ u_tern (mux4_tern)        1 × LUT6
     │   ├─ u_case (mux4_case)        1 × LUT6
     │   ├─ u_idx  (mux4_idx)         1 × LUT6
     │   ├─ u_gate (mux4_gate)        1 × LUT6
     │   └─ err                       1 × LUT4
     ├─ u_evt_detect (evt_detect)
     └─ u_evt_log (common/evt_log)    64 Einträge, LUTRAM
~~~

Jede Kern-Instanz trägt `(* keep_hierarchy = "yes" *)`. Ohne sie würde Vivado die vier gleichwertigen mux4 zu einer LUT6 zusammenlegen, `err` wäre konstant 0 und verschwände. Die Zellzahlen stehen als `EXPECT_CELLS` in `vivado/build.tcl`; jeder Build schreibt sechs `CHECK-CELLS`-Zeilen und bricht bei Abweichung ab. Die zeilenweise Erklärung des Kerns steht in [05](05_mux_core_zeile_fuer_zeile.md).

## Kern-Schnittstelle (wie alle Grundbausteine)

| Port | Breite | 22_mux |
| :--- | :-: | :--- |
| `x` | 16 | `x[3:0]` = d0…d3, `x[5:4]` = sel, Rest ungenutzt |
| `y` | 16 | `y[0]` mux2, `y[3]` tern, `y[4]` case, `y[5]` idx, `y[6]` gate; `y[2:1]` reserviert für Stufe 2 |
| `err` | 1 | mux4 uneinig |
| `cfg` | 8 | ungenutzt (Stufe 2: J13-Bank, Kettenabgriff) |
| `aux` | 32 | 0 |
| `la` | 7 | J13, siehe unten |
| `clk`, `rst_n`, `tick` | 1 | ungenutzt (kombinatorischer Kern) |

## Register-Map (`0x43C00000`, `C_S_AXI_ADDR_WIDTH = 6`)

| Offs. | Name | Bits |
| :-: | :--- | :--- |
| 0x00 | CTRL | [0] run, [6] soft_reset W1P, [7] clear_cnt W1P, [8] step W1P, [16:12] div (Schritt alle 2^div Takte) |
| 0x04 | INPUTS | [15:0] x (Bit-Schalter), [31:16] mask (1 = Bit vom Auto-Zähler) |
| 0x08 | STATUS | [15:0] y (registriert), [31:16] event_seq |
| 0x0C | ERR_CNT | Takte mit `err = 1` |
| 0x10 | APPLIED | [15:0] x am Kern, [31:16] Auto-Zähler |
| 0x14 | LA_CFG | [7:0] cfg an den Kern |
| 0x18 | VERSION | `0x22010000` |
| 0x1C | BUILD_TS | `USR_ACCESSE2` (Bitstream-Zeitstempel) |
| 0x20–0x2C | EVT_STATUS/TS/DATA/CTRL | Event-Log (common/evt_log) |
| 0x30 | TIME_NOW | 32-Bit-Zeit in Takten |
| 0x34 | AUX | 0 |
| 0x38 | AUTO_CNT | Auto-Zähler, 32 Bit |
| 0x3C | SNAP | [31:16] x_d, [15:0] y_r – zusammengehörig, ein Zugriff |

**Auto-Zähler und Maske:** Die Zählerbits werden der Reihe nach auf die gesetzten mask-Bits verteilt (wie der x86-Befehl PDEP). `mask = 0x003F` → x[5:0] zählt alle 64 Kombinationen; `mask = 0x0030` → nur sel zählt, d bleibt fest.

**SNAP:** STATUS und APPLIED getrennt zu lesen liefert bei laufendem Zähler unpassende Paare – zwei AXI-Zugriffe liegen ≈ 1 µs auseinander, und `y_r` entsteht aus dem x_r des Vortakts. `x_d <= x_r` läuft im selben Takt wie `y_r <= y_w`, also gehören `{x_d, y_r}` zusammen. Gefunden am Board (falsche Zeilen in der Wahrheitstabelle bei ERR_CNT = 0), dann als Test in `tb_axi_mux.v` nachgebildet, der am alten Stand scheiterte.

## J13-Belegung

Pins wie in 20_cdc_ringosc; J13 Pin 9/10 GND, 11/12 3,3 V, Pin 1 am Dreieck. Alle Signale außer dem Trigger laufen **kombinatorisch** zum Pin (`set_false_path` in `pmod_j13_la.xdc`).

| la | J13 | Signal |
| :-: | :-: | :--- |
| 0 | 1 | sel[0] |
| 1 | 3 | sel[1] |
| 2 | 5 | mux2 |
| 3 | 7 | mux4 tern |
| 4 | 2 | mux4 case |
| 5 | 4 | mux4 idx |
| 6 | 6 | mux4 gate |
| 7 | 8 | Trigger: 1 Takt (10 ns) bei jeder Änderung von x, registriert |

## Timing

`WNS = +2.240 ns`, `WHS = +0.022 ns`. Der längste Pfad liegt im Gerüst: `mask_r` → Bitverteilung (Präfixsumme über 16 Bits) → `x_next != x_r` → `trig_r`, 7 Logikstufen, 70 % Leitungslaufzeit. Der Kern ist flach (eine LUT-Stufe plus `err`). In der Vorlage war zuvor der Pfad `div_r` → Teilermaske → CE des Zählers der längste; die Maske ist seither registriert.

## Ressourcen

Gerüst `axi_mux_0`: 494 LUTs (davon 88 LUTRAM), 382 FFs. `build/ffs.rpt` zählt sie je Register (Funktion `ff_count` in `vivado/cell_count.tcl`). Abweichungen vom Quelltext:

| Register | im Code | im Chip | Grund |
| :--- | :-: | :-: | :--- |
| `y_r` | 16 | 5 | y[15:7] und y[2:1] sind im Kern konstant 0; `opt_design` entfernt die FFs (in der Synthese hält `keep_hierarchy` die Konstanten noch zurück) |
| `u_evt_detect/prev_status` | 16 | 5 | dieselben konstanten Bits |
| `u_evt_detect/wr_data` | 32 | 21 | 16 Bit event_seq + 5 Statusbits |
| `axi_awaddr`, `axi_araddr` | je 6 | je 4 | die Bits [1:0] werden nie gelesen (Wortadressen, Dekodierung über [5:2]) |
| `x_r` | 16 | 16 + 2 Replikate | `x_r_reg_lopt_replica`: `opt_design` verdoppelt zwei FFs mit hoher Last (vermutlich sel = x[5:4], das alle fünf Kern-LUTs, J13 und die Rücklesepfade treibt) |
| `x_d` | 16 | 16 | alle Bits werden über SNAP gelesen |

Summe Gerüst ohne Event-Log/-Detektor 286, `u_evt_detect` 28, `u_evt_log` 68. Lehre: Die Synthese entfernt nicht nur Logik, sondern auch Flipflops mit konstantem oder ungelesenem Inhalt, und sie fügt Kopien ein, wenn ein FF zu viele Eingänge treiben muss.

## Tests

| Testbench | Prüfungen | Inhalt |
| :--- | :-: | :--- |
| `tb_mux.v` | 512 | alle 64 Kombinationen × 8 Prüfungen gegen ein arithmetisches Referenzmodell; X-Tabelle (nur Ausgabe) |
| `tb_axi_mux.v` | 157 | Registerkarte, WSTRB, Auto-Zähler mit Maske, run/div/step, J13, Trigger, Event-Log, SNAP bei laufendem Zähler, soft_reset |
| Gegenproben | – | `BUG_CASE` (Zweige 1↔2): 32 Fehler, `BUG_IDX` (`d[~sel]`): 64 Fehler |
| Latch-Übung | – | `LATCH_CASE`: Yosys muss ein Latch finden; ohne Makro keines |
| `test_sw.sh` | 36 | Backend im Mock: IO_SPEC, core_model, API, Events, SNAP-Konsistenz, Fehlerfälle |
