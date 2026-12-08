# 21_alu8_slice — Verilog Deep Dive & AXI4-Lite Register-Map

## Modul-Hierarchie

~~~
axi_alu8_slice                 AXI4-Lite, Mux Kern/BIST, Anzeige-Haltespeicher
+-- alu8_slice_core  u_core    (keep_hierarchy) Auswahl B/Cin/Einschub, Flags, UPD
|   +-- alu4_slice   u_lo      Bit 3..0
|   `-- alu4_slice   u_hi      Bit 7..4, Cin = C4 von u_lo
+-- alu_selftest     u_st      (keep_hierarchy) Stimulus, Vergleich, MISR, Injektion
|   `-- alu8_ref     u_ref     flache Referenz, anders formuliert
+-- evt_detect       u_evt_detect
`-- evt_log          u_evt_log (common/rtl)
~~~

`tb/ref_alu_8bit_04.v` ist die ALU aus `04_alu_8bit`, byte-gleich kopiert; sie wird nur in der Simulation verwendet.

## `alu4_slice`

Drei Modi: Addierer (`f = a + b + cin`, `cout`, `c3` = Übertrag in Bit 3), Logik (`lop` AND/OR/XOR/NOT), Rechtsschieben (`f = {sr_in, a[3:1]}`). `sr_out = a[0]` in jedem Modus. `p`/`g` sind Gruppen-Propagate und -Generate aus a und b; im Addierer gilt `cout = g | (p & cin)` — genau die Gleichung, mit der der 74182 in Stufe 3 den Übertrag vorausberechnet.

## `alu8_slice_core`

Die Auswahl im Verbund (Tabelle in [01](01_allgemeine_beschreibung.md)) bestimmt `bx`, `ci`, den Einschub `ins` und `vmask`. Flags:

~~~
C = (mode == SHR) ? sr_out(lo) : c8          V = (c7 ^ c8) & ~vmask
Z = z_hi & z_lo                              N = f_hi[3]
~~~

Der Kern ist rein kombinatorisch. Vivado setzt dafür 60 LUT-Zellen und keinen CARRY4 ein, Yosys dagegen 5 CARRY4 (Vergleich mit der Referenz im nächsten Abschnitt).

## Entwurfsentscheidungen und Alternativen

**Warum Scheiben:** Ressourcen sind nicht der Grund. Im FPGA kostet ein Addierer mit vorgeschaltetem ~B-Mux so viel wie ein Subtrahierer. Die Scheibengrenze ist die Schnittstelle für die nächsten Stufen: Das Gattermodell (Stufe 2) und 74182 bzw. Carry-Select (Stufe 3) ersetzen `alu4_slice` oder die Verbindung C4, ohne Auswahl, Flags und Tests des Kerns anzufassen. Deshalb führt jede Scheibe schon jetzt P, G und Z heraus.

**Die flache Alternative gibt es schon:** `alu8_ref`, die Referenz im BIST. Sie ist absichtlich anders formuliert: C als Vergleich (Ergebnis > 255 bzw. A >= y + Borgen), V als Bereichsprüfung, INC/DEC mit y = 1. Gemessen an HW `0x21010000` (Vivado: Zellen je Instanz nach der Implementierung; Yosys: `synth_xilinx` des einzelnen Moduls):

| Modul | Vivado LUT | Vivado CARRY4 | Vivado MUXF7 | Yosys LUT | Yosys CARRY4 |
| :--- | :---: | :---: | :---: | :---: | :---: |
| `alu8_slice_core` (`u_core`) | 60 | 0 | 5 | 61 | 5 |
| `alu8_ref` (`u_st/u_ref`) | 87 | 13 | 3 | 90 | 17 |

Die Scheibenversion ist kleiner, weil alle Flags aus einem Übertragspfad abfallen (C = c8, V = c7 ^ c8). Die Referenz braucht für Vergleich und Bereichsprüfung eigene Addierer. Vivado setzt im Kern keinen CARRY4 (4 Bit breit, Auswahl davor), Yosys schon. `utilization_hier.rpt` meldet für `u_core` 51 LUTs: Es zählt belegte LUT-Plätze, hier sind Zellen gezählt, und zwei Zellen können sich einen LUT6-Platz teilen.

**Fallen der flachen Form:** `sum = a - b; C = sum[8]` liefert das Borgen (Konvention von 11), nicht "kein Borgen" wie 04 und 21. LSL und LSR brauchen C aus A7 bzw. A0, nicht aus der Summe; ohne V-Maske meldet ROL Überläufe, die 04 nicht kennt. Ein schnell geschriebener Behavioral-Entwurf fällt in `tb_alu8_ref` sofort durch, dafür gibt es die Testbench.

**Was Stufe 1 nicht zeigt:** Die Scheiben addieren mit `+`, und die Synthese löst die Grenze zwischen `u_lo` und `u_hi` auf (`keep_hierarchy` nur auf `u_core` und `u_st`). Laufzeitunterschiede zwischen Ripple und Lookahead werden erst mit dem Gattermodell bzw. einer eigenen Messinstanz sichtbar.

## `alu_selftest`

Dreistufige Pipeline: Stufe 0 legt `{cin, b, a}` = 0..131071 je freigegebenem OP an (OP aufsteigend), Stufe 1 registriert Kern- und Referenzausgang (mit Injektion auf der Kern-Seite), Stufe 2 vergleicht, zählt (sättigend), merkt den ersten Fehler und schiebt die MISR:

~~~
sig = (sig << 1) ^ (sig[31] ? 32'h04C11DB7 : 0) ^ {16'd0, upd, n, z, c, v, r}
~~~

`opmask` und die Injektion werden beim Start übernommen. Injektion: `inj_mode` 1 = stuck-at-0, 2 = stuck-at-1; `inj_sel` 0..7 = R0..R7, 8 N, 9 Z, 10 C, 11 V.

## Register-Map (`0x43C00000`, `C_S_AXI_ADDR_WIDTH = 7`)

| Offset | Name | R/W | Bits |
| :--- | :--- | :---: | :--- |
| `0x00` | CTRL | RW | [0] soft_reset W1P, [2] st_start W1P, [3] st_abort W1P, [6:4] MODEL (0 = Verhalten) |
| `0x04` | OPERANDS | RW | [7:0] A, [15:8] B, [19:16] OP, [20] CIN — byteweise über WSTRB |
| `0x08` | RESULT | R | [7:0] R |
| `0x0C` | FLAGS | R | [3:0] N Z C V, [7:4] UPD N Z C V, [8] H (C4), [9] P_lo, [10] G_lo, [11] P_hi, [12] G_hi, [13] Z_lo, [14] Z_hi |
| `0x10` | STATUS | R | [31:16] event_seq, [15:0] {N Z C V, OP, R} |
| `0x14` | ST_STATUS | R | [0] busy, [1] done, [2] pass, [3] aborted, [31:16] Fehler je OP (err_map) |
| `0x18` | VERSION | R | `0x21010000` |
| `0x1C` | BUILD_TS | R | `USR_ACCESSE2` |
| `0x20`–`0x30` | EVT_* | | Event-Log wie in `common/rtl/evt_log.v` (STATUS, HEAD_TS, HEAD_DATA, CTRL, TIME_NOW) |
| `0x34` | ST_ERR_CNT | R | Fehlvergleiche, sättigend |
| `0x38` | ST_FIRST_IN | R | {cin, op, b, a} des ersten Fehlers |
| `0x3C` | ST_FIRST_OUT | R | [31:16] erwartet, [15:0] Kern, je {UPD, N Z C V, R} |
| `0x40` | ST_SIG | R | MISR-Signatur |
| `0x44` | ST_PROGRESS | R | aktueller Vektor {cin, op, b, a} |
| `0x48` | ST_INJECT | RW | [1:0] Modus, [7:4] Ziel |
| `0x4C` | ST_OPMASK | RW | [15:0], Reset `FFFF` |
| `0x50` | ST_VEC_CNT | R | geprüfte Vektoren |

RESULT, FLAGS und STATUS zeigen den **letzten manuellen Stand**: Während `busy` treibt der BIST die Kern-Eingänge, die Anzeige hält.

## Timing

`WNS = +1.787 ns` bei 100 MHz. Der längste gemeldete Pfad läuft von `u_st/t_a_reg` über den Eingangs-Mux und den Kern nach `disp_flags_reg`. Er ist funktional ein **Falschpfad**: `disp_*` übernimmt nur bei `!st_busy`, und dann wählt der Mux `a_r`, nicht `t_a`. Die statische Timing-Analyse kennt diese Abhängigkeit nicht. Der Flag-Pfad des Kerns (zwei Scheiben im Ripple, dann Null-Erkennung) ist trotzdem der echte Engpass; für den Laufzeitvergleich in Stufe 3 braucht es eine eigene Messinstanz mit Registern direkt um den Kern.

## Tests

| Testbench | Prüfungen | Inhalt |
| :--- | :---: | :--- |
| `tb_alu4_slice` | 9 | alle 6144 Vektoren einer Scheibe gegen Ganzzahlmodell, `cout = g ∨ (p ∧ cin)` |
| `tb_alu8_ref` | 38 | `alu8_ref` gegen 04 über 2 M Vektoren, UPD gegen Spezifikation, Grenzfälle |
| `tb_alu8_slice` | 35 | Scheibenkern gegen `alu8_ref` und 04 über 2 M Vektoren, H, P/G, Z je Scheibe |
| `tb_alu_selftest` | 12 | BIST-Volllauf gegen Python-Signatur, Stuck-at mit analytisch bekannter Fehlerzahl, Abbruch |
| `tb_axi_alu8_slice` | 86 | Register, WSTRB, Event je Schreibzugriff, BIST über AXI, Haltespeicher, Soft-Reset |

Jede Prüfgruppe hat eine Gegenprobe mit absichtlich eingebautem Fehler (z. B. ROL ohne V-Maske → genau 65 536 Fehler). Eine Falle aus der Entwicklung: In `a[3:0] + ~b[3:0]` wird `b` zuerst auf die 5 Bit des Ausdrucks erweitert und dann invertiert; `{1'b0, ~b[3:0]}` erzwingt die 4-Bit-Inversion.
