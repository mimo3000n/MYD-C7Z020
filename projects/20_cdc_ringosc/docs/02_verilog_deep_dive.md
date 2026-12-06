# 20_cdc_ringosc — Verilog Deep Dive

*English version: [en/02_verilog_deep_dive.md](en/02_verilog_deep_dive.md)*

## 1. Module

| Datei | Inhalt |
| :--- | :--- |
| `rtl/ro_ring.v` | Ring für die Synthese: `LUT2` (INIT `4'h7`, NAND aus `en` und Rückführung) + 14 × `LUT1` (INIT `2'b01`), alle mit `DONT_TOUCH`. Netze `n[14:0]` mit `ALLOW_COMBINATORIAL_LOOPS`. Ausgang über `BUFG`. `en = 0` → Ring steht, `ro = 1`. |
| `rtl/ro_ring_sim.v` | Verhaltensmodell für Icarus, gleiches Modul `ro_ring`: Halbperiode `STAGES · 0,4813 ns` (bewusst kein rationales Verhältnis zu 10 ns), normalverteilter Jitter 50 ps. `sim.sh` nimmt diese Datei, `build.sh` die echte. |
| `rtl/cdc_ringosc_core.v` | Ring-Domäne: `ro_div` (24 Bit, ohne Reset, Init 0), `async_q <= ro_div[div_k]`. clk-Domäne: Frequenzzähler, Synchronisierer A/B, Messfenster, RNG, Statuswort. |
| `rtl/axi_cdc_ringosc.v` | AXI4-Lite-Slave, Registerbank, W1P-Pulse, `USR_ACCESSE2`, Instanzen von Kern, `evt_detect` und `common/rtl/evt_log.v` |
| `rtl/evt_detect.v` | schreibt bei jeder Änderung des Statusworts `{event_seq, status_word}` ins Event-FIFO |
| `rtl/heater.v` | ab 0x2003: 4 Heizgruppen zu je `HEAT_FF` Flipflops (Synthese 4096, Simulation 16), die bei Freigabe in jedem Takt kippen |

Ab 0x2003 instanziiert der Kern `ro_ring` ein zweites Mal als REF (`u_ring_ref`) mit einem 4-Bit-Teiler. Der Teiler REF ÷ 1024 für J13 hängt als Ripple-Stufe `ref_hi` an `ref_div[3]`, damit das Ringnetz keine Zusatzlast bekommt und DUT und REF symmetrisch bleiben.

### 1.1 Warum `async_q` und nicht `ro_div[div_k]` direkt

Der Multiplexer über die 24 Teilerbits ist Kombinatorik. Eine Umschaltung von `div_k` (aus der clk-Domäne) könnte am Mux-Ausgang Glitches erzeugen, die der Synchronisierer als Flanke sieht. `async_q` ist ein FF im Ring-Takt, also ein sauberer Ausgang. `div_k` ist quasi-statisch: Nach einer Umschaltung ist `async_q` einige Ringtakte unbestimmt, danach stabil. Diese Kreuzung ist in `constraints_impl.xdc` als Waiver dokumentiert.

### 1.2 Synchronisierer A und B

```verilog
(* ASYNC_REG = "TRUE" *) reg sa1, sa2;
(* ASYNC_REG = "TRUE" *) reg sb1, sb2;
always @(posedge clk) begin
    sa1 <= async_q;  sa2 <= sa1;
    sb1 <= async_b;  sb2 <= sb1;   // async_b = async_q (Simulation: + SIM_SKEW_PS)
end
assign sync_lvl = one_ff ? sa1 : sa2;   // Zählpfad: 1 oder 2 Stufen
wire dis = sa2 ^ sb2;                    // Uneinigkeit, nach je 2 Stufen verglichen
```

Verglichen wird nach der zweiten Stufe, damit eine eventuelle Metastabilität der ersten Stufe nicht in den Vergleicher läuft. Die Uneinigkeit selbst entsteht schon beim ersten Abtasten.

`SIM_SKEW_PS` verzögert in der Simulation den Pfad B (`assign #(…)`). Damit hat die Testbench einen bekannten Sollwert für Δt. In der Synthese ist der Parameter 0, und der Zweig mit der Verzögerung existiert nicht.

### 1.3 Frequenzzähler, Messfenster, RNG

- **Frequenz:** `f_sync` (2 FF) auf `ro_div[3]`, steigende Flanken je Torzeit (`GATE_CYC` = 10⁸, Simulation 2000). `freq_valid` wird nach der ersten Torzeit gesetzt und bleibt gesetzt, auch bei Ring aus. Das Backend verwirft deshalb nach jedem Wert 0 (Ring war aus) das nächste, angeschnittene Ergebnis.
- **Messfenster:** `win_start` (W1P) löscht `CDC_CNT`/`DIS_CNT` und läuft `win_ms` Millisekunden (`MS_CYC` = 10⁵, Simulation 100). Danach `win_busy = 0`, `win_done = 1`. `win_ms = 0` wirkt wie 1.
- **RNG:** `r_sync` (2 FF) auf `ro_div[0]`, ein Rohbit alle 2<sup>`rng_exp`</sup> Takte, Paare 01 → 0, 10 → 1, 00/11 verworfen. `RNG_DATA` schiebt von rechts ein, `RNG_CNT` zählt Ausgabebits, `RNG_RAW` Rohbits.

## 2. Registerkarte (AXI `0x43C00000`)

| Adr. | Name | R/W | Bits |
| :-: | :--- | :-: | :--- |
| `0x00` | CTRL | R/W | `[0]` ro_en, `[1]` one_ff, `[6:2]` div_k (auf 23 begrenzt), `[7]` W1P clear, `[8]` W1P Fenster starten, `[9]` rng_en, `[13:10]` rng_exp, `[14]` W1P soft_reset, `[15]` log_lvl |
| `0x04` | WIN | R/W | `[15:0]` Fensterlänge in ms (byteweise schreibbar) |
| `0x08` | STATUS | R | `[31:16]` event_seq, `[15:0]` Statuswort: `[0]` ro_en, `[1]` Pegel (nur mit log_lvl), `[2]` win_busy, `[3]` one_ff, `[4]` freq_valid, `[5]` dis_tgl (kippt je Uneinigkeit), `[6]` rng_en, `[7]` win_done |
| `0x0C` | RO_FREQ | R | Flanken von ro/16 in der letzten Torzeit (× 16 = Hz) |
| `0x10` | CDC_CNT | R | Flanken hinter dem Synchronisierer im Fenster |
| `0x14` | DIS_CNT | R | Takte mit A ≠ B im Fenster |
| `0x18` | VERSION | R | `0xNNMMPPPP` aus `VERSION` |
| `0x1C` | BUILD_TS | R | `USR_ACCESSE2` |
| `0x20`–`0x30` | Event-Log | | wie Projekt 17/18 (`EVT_STATUS`, Kopf-Zeitstempel, Kopf-Daten, `EVT_CTRL`, `TIME_NOW`) |
| `0x34` | RNG_DATA | R | letzte 32 Ausgabebits |
| `0x38` | RNG_CNT | R | Anzahl Ausgabebits |
| `0x3C` | RNG_RAW | R | Anzahl Rohbits |
| `0x40` | CTRL2 | R/W | ab 0x2003: `[0]` dut_dc, `[1]` ref_burst, `[2]` ref_cont, `[7:4]` meas_exp, `[11:8]` heat_en (je Gruppe), ab 0x2004 `[15:12]` heat_per (0 = dauernd, n = Periode 2<sup>n+20</sup> Takte) |
| `0x44` | REF_CNT | R | REF-Flanken / 16 der letzten Torzeit |
| `0x48` | S_DUT | R | DUT im letzten Messtor |
| `0x4C` | S_REF | R | REF im selben Messtor |
| `0x50` | S_SEQ | R | Zahl der Messtore |
| `0x54` | GATE_CNT | R | Zahl der Torzeiten |
| `0x58` | HEAT_INFO | R | `[15:0]` FF je Gruppe, `[19:16]` Zahl der Gruppen, `[29]` Heizphase, `[30]` Messtor läuft, `[31]` Heiz-Abgriff |

Statuswort ab 0x2003 zusätzlich: `[8]` dut_dc, `[9]` ref_burst, `[10]` ref_cont, `[11]` heat_on. Das Messtor steht bewusst nicht im Statuswort (ein Ereignis je Sekunde), und `heat_on` zeigt die Freigabe, nicht die Phase, sonst liefe das Event-Log bei kurzen Heizperioden über.

Reset: ring aus, k = 10, rng_exp = 4, WIN = 1000 ms. `clear` löscht Zähler, Fenster und RNG, nicht aber den Frequenzzähler. `soft_reset` setzt Kern und Event-Log zurück.

## 3. Constraints und Build-Prüfung

| Datei | Inhalt |
| :--- | :--- |
| `vivado/constraints.xdc` | `USR_ACCESS TIMESTAMP`; `ALLOW_COMBINATORIAL_LOOPS` auf `*/u_ring/n*`; `LUTLP-1` als Warning; `create_clock ro_clk 5 ns` am `u_ring/u_bufg/O` |
| `vivado/constraints_impl.xdc` | nur Implementierung (`USED_IN_SYNTHESIS false`): `set_clock_groups -asynchronous` zwischen `clk_fpga_0` und den Ringtakten, `create_waiver` für die gewollten CDC-1-Kreuzungen; ab 0x2003 Pblocks `pb_ring_dut` (`SLICE_X80Y130:X81Y133`) und `pb_ring_ref` (`X80Y136:X81Y139`) mit `EXCLUDE_PLACEMENT` und gleicher relativer `LOC`-Platzierung je Stufe, dazu `pb_heat_g0` … `g3` in vier Höhen |
| `vivado/pmod_j13_la.xdc` | ab 0x2003: `la[7:0]` auf J13, LVCMOS33, SLEW FAST, DRIVE 8, `set_false_path` zu den Ports |

`clk_fpga_0` stammt aus der PS7-IP und existiert in der Top-Synthese noch nicht. Deshalb liegen die Taktgruppen in einer eigenen Datei nur für die Implementierung. `build.tcl` prüft nach dem Routing:

```text
CHECK: WNS=1.644 ns WHS=0.025 ns Latches=0 FDCE/FDPE=0 Ring-LUTs=15 Ring-BUFG=1 REF-LUTs=15 REF-BUFG=1 LOC=30 Heiz-FF=16384 SRL=0
CHECK-HEAT: G0=4096FF@Y109-134 G1=4096FF@Y79-104 G2=4096FF@Y45-70 G3=4096FF@Y0-18
```

Abbruch, wenn Timing verletzt ist, Latches oder asynchrone Resets auftauchen, ein Ring unvollständig ist (hat Vivado ihn wegoptimiert, liefert der Build keinen toten Bitstream), nicht alle 30 Ring-LUTs fest platziert sind oder Heiz-FFs fehlen. `CHECK-HEAT` meldet die tatsächliche Lage jeder Heizgruppe, denn ein zu kleiner Pblock wird weich statt den Build abzubrechen. Der Takt für J13 geht über ein `ODDR` (unter `ifdef SYNTHESIS`, die Simulation nimmt ein `assign`). Dazu kommen `clocks.rpt`, `cdc_report.rpt` (2 Endpunkte Waived) und `drc.rpt` (2 × LUTLP als Warning).

## 4. Testbenches

### `tb/tb_cdc_ringosc.v` (33 Prüfungen)

Zwei Kerne parallel: `dut` mit `SIM_SKEW_PS = 50`, `dut0` ohne Versatz als Gegenprobe. Referenzzähler zählen die Flanken direkt am Ring und an `async_q`.

| Gruppe | Prüfungen |
| :--- | :--- |
| A | Ring aus → Frequenz 0; Ringmodell im Bereich; `freq_cnt` = Ringflanken / 16 (± 2); Statusbits |
| B | k = 3: `CDC_CNT` = Referenz (± 2), Fensterende, Zähler eingefroren, 1-FF-Modus, `win_ms = 0` |
| C | k = 0, 300 ms: Δt-Schätzung trifft 50 ps (30 … 75, gemessen 48–54 über vier Seeds); Gegenprobe ohne Versatz: 0 Uneinigkeiten |
| D | RNG: Rohbit alle 16 Takte, Ausbeute < 50 %, Wort nicht konstant, `rng_en = 0` hält an |
| E | `clear`, `log_lvl` ein/aus, Ring wieder aus |
| F | ab 0x2003: REF ohne Freigabe steht, REF zählt (Simulation 5 % langsamer), Messtor bei `meas_exp` 0 und 2, volle Torzeit im Messtor, Ringe stehen außerhalb, Statusbits `dut_dc`, `ref_burst`, `heat_on` |

Lehre aus der Entwicklung: Mit exakt 14,4 ns Periode (rational zu 10 ns) lag die Δt-Schätzung bei 38 statt 50 ps, weil die Phase nur wenige Punkte im Takt trifft. Deshalb `0,4813 ns` pro Stufe im Modell. Am Board kann dasselbe passieren, deshalb Messungen über mehrere k vergleichen.

### `tb/tb_axi_cdc_ringosc.v` (89 Prüfungen)

VERSION, BUILD_TS, Reset-Werte, CTRL zurücklesen, k-Begrenzung, W1P-Bits lesen 0, WIN byteweise, RO_FREQ, Fensterablauf über STATUS, CDC_CNT, DIS_CNT = 0 ohne Versatz, RNG-Zähler, Event-Log-Einträge, `clear`, `soft_reset`. Ab 0x2003 Gruppe G: CTRL2, HEAT_INFO, Heizgruppen kippen bzw. stehen, REF_FREQ, S_SEQ, S_REF, GATE_CNT. Ab 0x2004 Gruppe H: `heat_per` zurücklesen, Periode und Tastverhältnis, nur freigegebene Gruppen, J13-6 zeigt die Phase, Statuswort zeigt die Freigabe, neue Periode beginnt mit „an“, `heat_per = 0` heizt dauernd. Jede AXI-Transaktion prüft zusätzlich die Antwort `OKAY`.

## 5. Ressourcen

Stand `0x20020001` (ohne REF und Heizer): 818 LUTs (140 als LUTRAM für das Event-FIFO, 15 im Ring), 998 Register (970 FDRE, 28 FDSE), 2 BUFG, keine Latches, keine FDCE/FDPE.

Stand `0x20040000`: zusätzlich der REF-Ring (15 LUTs, 1 BUFG), 16 384 Heiz-FFs, ein `ODDR`, WNS +1,644 ns, WHS +0,025 ns. Die Gesamtauslastung wurde für diesen Build nicht protokolliert.
