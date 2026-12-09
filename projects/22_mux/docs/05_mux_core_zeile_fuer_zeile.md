# 22_mux — `mux_core.v` Zeile für Zeile

Ziel dieser Datei: verstehen, **was** jede Zeile des Lernkerns tut, **warum** sie so geschrieben ist und **warum nicht anders**. Grundlage ist der Stand HW `0x22010000` (Stufe 1). Zeilennummern **Z1–Z82** beziehen sich auf `rtl/mux_core.v`.

**Lesetipp:** Den Quelltext daneben mit Zeilennummern öffnen (`cat -n rtl/mux_core.v`). Bitmuster wie `0110` sind binär und von links nach rechts d3 d2 d1 d0 zu lesen. Alle Beispielwerte in dieser Datei sind mit Icarus am echten Code nachgerechnet, die Zellzahlen stammen aus dem Vivado-Build.

## Grundidee in einem Satz

Ein Multiplexer ist ein **Umschalter**: Ein Auswahlsignal `sel` bestimmt, welcher von mehreren Dateneingängen am Ausgang erscheint. Der Kern beschreibt denselben 4:1-Mux auf vier verschiedene Arten und lässt alle vier nebeneinander laufen, dazu einen 2:1-Mux.

~~~
   d[3:0] = x[3:0]       sel[1:0] = x[5:4]
      |  |  |  |              |
      v  v  v  v              v
   +----------------------------------+
   |  u_tern   ? : verschachtelt      |--> y[3]
   |  u_case   case in always @(*)    |--> y[4]
   |  u_idx    d[sel]                 |--> y[5]   alle vier: dieselbe Funktion
   |  u_gate   UND-ODER               |--> y[6]
   +----------------------------------+
   |  u_mux2   sel[0] ? d1 : d0       |--> y[0]
   +----------------------------------+
   err = 1, wenn sich die vier mux4 nicht einig sind
~~~

Wahrheitstabelle des mux4 in Kurzform: sel = 0 → d0, sel = 1 → d1, sel = 2 → d2, sel = 3 → d3.

## Abkürzungen

| Kürzel | Bedeutung |
| :--- | :--- |
| mux | Multiplexer (lat. *multiplex*, vielfach): wählt einen von n Eingängen |
| mux2 / mux4 | Multiplexer mit 2 bzw. 4 Dateneingängen (2:1, 4:1) |
| d0 … d3 | Dateneingänge, hier `d[0]` … `d[3]` |
| sel | *select*, Auswahl; bei 4 Eingängen 2 Bit |
| tern | *ternary*, der dreistellige Operator `? :` |
| idx | *index*, Bitauswahl `d[sel]` |
| gate | Gatterform: UND-, ODER- und NICHT-Verknüpfungen |
| LUT | *Look-Up Table*, Wahrheitstabelle im FPGA; LUT6 = 6 Eingänge, 64 Einträge |
| MUXF7 / MUXF8 | feste Umschalter im Slice, die zwei LUT6 zu einer 7- bzw. 8-Eingangs-Funktion verbinden |
| x | in der Simulation: unbekannter Wert |
| keep_hierarchy | Synthese-Attribut: Modulgrenze nicht auflösen |

## Z1 — `` `timescale 1ns / 1ps ``

Zeiteinheit 1 ns, Auflösung 1 ps; jede `.v`-Datei im Projekt beginnt gleich. Ausführlich erklärt in 21_alu8_slice/docs/05, Abschnitt S1. Für den Mux ist sie nur in der Testbench wichtig (`#1` = 1 ns), denn der Kern selbst enthält keine Verzögerungen.

## Z2–Z9 — Kopfkommentar

Der Kommentar listet die fünf Schreibweisen und sagt, **warum** jede ein eigenes Modul ist: Vivado erkennt, dass die vier mux4 dieselbe Funktion berechnen, und würde sie sonst zu **einer** LUT zusammenlegen. Dann gäbe es nichts mehr zu vergleichen, `err` wäre konstant 0 und würde ebenfalls verschwinden. Der Kommentar nennt den Grund, nicht nur die Maßnahme. Wer später `keep_hierarchy` „aufräumt“, weiß dann, was er verliert.

## Z11–Z13 — `mux2`

~~~verilog
module mux2 (input wire d0, input wire d1, input wire s, output wire y);
    assign y = s ? d1 : d0;
endmodule
~~~

**Z11, die Portliste in einer Zeile.** Vier einzelne Leitungen ohne `[..]`, also je 1 Bit. `input wire` heißt: Eingang, als Leitung. `wire` dürfte man weglassen (es ist die Voreinstellung), ausgeschrieben ist es eindeutiger.

**Z12, der Kern des Ganzen.** `s ? d1 : d0` liest sich „wenn s, dann d1, sonst d0“. Die Reihenfolge ist eine beliebte Falle: Der Wert für **s = 1** steht **zuerst**. Wer `s ? d0 : d1` schreibt, hat einen invertierten Mux. Die erschöpfende Testbench findet das sofort.

| s | d1 | d0 | y |
| :-: | :-: | :-: | :-: |
| 0 | – | 0 | 0 |
| 0 | – | 1 | 1 |
| 1 | 0 | – | 0 |
| 1 | 1 | – | 1 |

**Hardware:** 3 Eingänge → **1 × LUT3** (Vivado, `cells.rpt`). Die LUT kennt kein `? :`, sie speichert nur die 8 Ausgangswerte der Wahrheitstabelle.

**Bei unbekanntem s** vergleicht `? :` beide Zweige Bit für Bit (L01): Mit d0 = d1 ist das Ergebnis trotzdem bekannt. In der X-Tabelle der Testbench liefert `mux2` bei d = 1111 und sel = xx eine 1.

**Warum nicht anders?** `assign y = (s & d1) | (~s & d0);` ist dieselbe Funktion in Gatterform, aber bei s = x pessimistischer (siehe Z49–Z52). `if` geht nur in einem `always`-Block und behandelt x wie 0 (siehe Alternativen).

## Z15–Z18 — `mux4_tern`, verschachteltes `? :`

~~~verilog
module mux4_tern (input wire [3:0] d, input wire [1:0] sel, output wire y);
    assign y = sel[1] ? (sel[0] ? d[3] : d[2])
                      : (sel[0] ? d[1] : d[0]);
endmodule
~~~

**Z15:** `d` ist jetzt ein 4-Bit-Vektor, `sel` ein 2-Bit-Vektor. Vier Leitungen unter einem Namen (L01, F2).

**Z16–Z17, ein Baum aus drei mux2.** Das obere Bit `sel[1]` entscheidet zuerst zwischen „oben“ (d3/d2) und „unten“ (d1/d0), dann wählt `sel[0]` innerhalb der Hälfte:

~~~
            sel[0]            sel[1]
   d3 --+--[mux2]--+
   d2 --+          +--[mux2]-- y
   d1 --+--[mux2]--+
   d0 --+
~~~

Die Klammern sind nicht nötig (`? :` bindet von rechts), machen den Baum aber lesbar. Der Zeilenumbruch ist frei, Verilog kennt kein Zeilenende als Befehlsende, erst das `;` beendet die Anweisung.

**Beispiel (nachgerechnet):** d = 0110, sel = 10 (2). `sel[1] = 1` → linker Zweig `(sel[0] ? d[3] : d[2])`; `sel[0] = 0` → `d[2] = 1`. Ergebnis 1.

**X-Verhalten:** **genau** in jeder Zeile der X-Tabelle. Beispiel d = 1100, sel = 1x: `sel[1] = 1` ist bekannt, also linker Zweig; dort ist `sel[0]` unbekannt, aber d3 = d2 = 1 → Ergebnis 1. Physikalisch ist das richtig: Egal wie `sel[0]` steht, beide Kandidaten sind 1.

**Warum nicht anders?** Man könnte zuerst nach `sel[0]` verzweigen. Das ist ebenso richtig, nur ist der Baum dann nach geraden und ungeraden Indizes sortiert, was schwerer zu lesen ist. Die Hardware ist in beiden Fällen dieselbe LUT6.

## Z20–Z39 — `mux4_case`, `case` in `always @(*)`

~~~verilog
module mux4_case (input wire [3:0] d, input wire [1:0] sel, output reg y);
    always @(*) begin
        case (sel)
            2'd0: y = d[0];
            ...
            2'd3: y = d[3];
            default: y = 1'bx;
        endcase
    end
endmodule
~~~

**Z20, `output reg y`.** y bekommt seinen Wert in einem `always`-Block, darum muss es `reg` sein. `reg` heißt hier **nicht** Flipflop, sondern „Variable, die in einem Block zugewiesen wird“ (L01b). Ob Hardware-Speicher entsteht, entscheidet allein, **wie** zugewiesen wird.

**Z21, `always @(*)`.** Der Block läuft jedes Mal, wenn sich ein Signal ändert, das er liest (hier d und sel). `@(*)` setzt diese Liste automatisch zusammen. Früher schrieb man sie von Hand (`@(d or sel)`); vergaß man ein Signal, reagierte die Simulation nicht darauf, die Synthese aber schon – ein klassischer Mismatch.

**Z22, `case (sel)`.** Vergleicht `sel` der Reihe nach mit den Zweigen und führt den ersten passenden aus. Anders als in C gibt es **kein Durchfallen** in den nächsten Zweig und kein `break`.

**Z23, `2'd0`.** Eine Konstante: 2 Bit breit, dezimal, Wert 0. Die Breite passt zu `sel`. Nur `0` ginge auch (32 Bit), aber die ausgeschriebene Breite dokumentiert, womit verglichen wird.

**Z24–Z30, Gegenprobe `BUG_CASE`.** Mit `-D BUG_CASE` vertauschen sich die Zweige 1 und 2. `sim.sh` verlangt, dass eine Testbench das bemerkt. Erwartet und gemessen: **32 Fehler** (16 falsche Vektoren × 2 Prüfungen, siehe „Gemessen“).

**Z31–Z36, Latch-Übung `LATCH_CASE`.** Ohne Zweig 3 und ohne `default` bekommt y bei sel = 3 **keinen** Wert. Ein kombinatorischer Block, der in einem Fall nichts zuweist, muss sich den alten Wert merken – das ist ein **Latch**. Yosys findet ihn (`sim.sh`: „Latch erkannt“), Vivado baute ein LDCE und der Build-Check bräche ab. In der Simulation sieht man ihn nur indirekt: y klebt bei sel = 3 auf dem letzten Wert, die Testbench zählt **16 Fehler**, abhängig von der Testreihenfolge.

**Z35, `default: y = 1'bx;`.** Zwei Bedeutungen, je nach Werkzeug:

| Werkzeug | Bedeutung von `y = 1'bx` |
| :--- | :--- |
| Synthese | „egal“ (*don't care*): Vivado darf hier einsetzen, was die Logik kleiner macht |
| Simulation | „unbekannt“: Bei sel = x landet der Block hier und zeigt x |

Bei 2 Bit `sel` und vier Zweigen kann `default` in Hardware nie greifen. Es wirkt nur in der Simulation, und dort zeigt es ehrlich an, dass sel unbekannt ist.

**Was wäre ohne `default` (alle vier Zweige vorhanden)?** Mit Icarus und Yosys nachgeprüft:

| | ohne `default` |
| :--- | :--- |
| Yosys | **kein** Latch – alle vier sel-Werte sind abgedeckt |
| Icarus bei sel = x | y **behält** den alten Wert (kein Zweig passt) |

Die Synthese baut also einen Mux, die Simulation verhält sich wie ein Latch. Das ist ein Simulation/Synthese-Mismatch – darum steht `default` da.

**X-Verhalten:** **pessimistisch.** Bei sel = xx oder 1x liefert `case` immer x, auch dort, wo das Ergebnis feststeht (d = 1111).

## Z41–Z47 — `mux4_idx`, Bitauswahl `d[sel]`

~~~verilog
module mux4_idx (input wire [3:0] d, input wire [1:0] sel, output wire y);
    assign y = d[sel];
endmodule
~~~

**Z45, der Index ist ein Signal.** `d[2]` mit einer Konstanten ist nur eine Verbindung zur Leitung d[2]. `d[sel]` mit einem **Signal** als Index heißt: „Je nach sel eine andere Leitung“ – das ist genau ein Mux. Die kürzeste Schreibweise, und die, die bei breiten Muxen (16:1, 32:1) lesbar bleibt.

**Lesen gegen Schreiben:** Steht `d[sel]` **rechts** vom `=`, entsteht ein **Multiplexer** (viele → einer). Steht es **links** (`q[sel] <= wert;`), entsteht ein **Decoder**: Nur die eine Stelle wird beschrieben. Das ist der Übergang zu Projekt 23.

**Z43, Gegenprobe `BUG_IDX`.** `~sel` spiegelt den Index (0↔3, 1↔2) und trifft damit **jeden** sel-Wert: **64 Fehler**, doppelt so viele wie bei `BUG_CASE`.

**X-Verhalten:** **pessimistisch.** Ein ganz oder teilweise unbekannter Index liefert immer x. Ebenso ein Index außerhalb des Bereichs, etwa `d[sel]` mit 3 Bit `sel` und sel = 5: Lesen liefert x, die Synthese setzt dort beliebige Werte ein.

## Z49–Z52 — `mux4_gate`, UND-ODER-Form

~~~verilog
module mux4_gate (input wire [3:0] d, input wire [1:0] sel, output wire y);
    assign y = (d[0] & ~sel[1] & ~sel[0]) | (d[1] & ~sel[1] &  sel[0])
             | (d[2] &  sel[1] & ~sel[0]) | (d[3] &  sel[1] &  sel[0]);
endmodule
~~~

**Aufbau, Summe von Produkten:** vier UND-Terme, je einer pro Eingang, durch ODER verbunden. Jeder Term ist „dieser Eingang UND genau diese sel-Kombination“. `~sel[1] & ~sel[0]` ist nur bei sel = 00 wahr, `~sel[1] & sel[0]` nur bei 01 usw. Zu jedem sel-Wert ist also **genau ein** Term freigeschaltet.

**Beispiel (nachgerechnet):** d = 0110, sel = 10:

| Term | Rechnung | Wert |
| :--- | :--- | :-: |
| d0 & ~sel1 & ~sel0 | 0 & 0 & 1 | 0 |
| d1 & ~sel1 & sel0 | 1 & 0 & 0 | 0 |
| d2 & sel1 & ~sel0 | 1 & 1 & 1 | **1** |
| d3 & sel1 & sel0 | 0 & 1 & 0 | 0 |
| ODER | | **1** |

**`&` und `|` sind bitweise** (L01): Auf einzelnen Bits sind sie UND und ODER. Nicht verwechseln mit `&&` und `||`, den logischen Operatoren für Bedingungen; bei 1-Bit-Werten liefern beide dasselbe, bei Vektoren nicht.

**Hardware:** Die Gatter gibt es im Chip **nicht**. Vivado fasst alles innerhalb des Moduls zu **1 × LUT6** zusammen – dieselbe Zelle wie bei den drei anderen Schreibweisen (`cells.rpt`). Die Gatterform beeinflusst nur Lesbarkeit und Simulation.

**X-Verhalten:** je nach Werten genau oder pessimistisch. Bei d = 0000 ist jeder Term `0 & …` = 0, eine 0 entscheidet das UND → Ergebnis **0**, genau. Bei d = 1111 ist jeder Term `1 & x & x` = x, und x | x | x | x = **x** – obwohl physikalisch immer genau ein Term 1 ist. Das Modell sieht nicht, dass sich die Terme gegenseitig ablösen.

**Bezug zum Hazard:** Genau dieses Ablösen ist in echter Hardware aus Einzelgattern die Schwachstelle. Beim Umschalten von sel gibt es einen Moment, in dem der alte Term schon 0 und der neue noch nicht 1 ist (statischer 1-Hazard, L01). In Stufe 2 bekommt jedes Gatter eine eigene LUT, damit man das messen kann.

## Z54–Z82 — `mux_core`, der Kern

**Z54–Z56, Kommentar zur Belegung.** Welche Bits von x und y was bedeuten. Dieselbe Belegung steht in `IO_SPEC` im Backend (`sw/mux_web.py`) und in der Testbench. Der Kommentar ist die Stelle, an der man nachsieht, wenn die drei auseinanderlaufen.

**Z57–Z67, Ports.** Genau die Ports der Vorlage 99_bbtpl, damit das Gerüst (`axi_mux.v`) unverändert passt. `clk`, `rst_n`, `tick`, `cfg` werden in Stufe 1 **nicht benutzt**. Vivado warnt deswegen, Icarus nicht. Sie bleiben, weil die Schnittstelle für alle Grundbausteine gleich ist (die sequentiellen Bausteine 27–29 brauchen sie).

**Z68–Z69, `wire [3:0] d = x[3:0];`.** Eine Deklaration mit Zuweisung in einer Zeile, gleichwertig zu `wire [3:0] d; assign d = x[3:0];`. Der Zweck: Ab hier heißt es `d` und `sel` statt `x[3:0]` und `x[5:4]`. Es entsteht keine Hardware, nur ein zweiter Name für dieselben Leitungen.

**Z70, interne Leitungen.** Fünf 1-Bit-Leitungen für die Ausgänge der Instanzen. Mehrere Namen in einer Deklaration, durch Komma getrennt.

**Z72–Z76, die fünf Instanzen.**

~~~verilog
(* keep_hierarchy = "yes" *) mux4_case u_case (.d(d), .sel(sel), .y(y4_case));
~~~

| Teil | Bedeutung |
| :--- | :--- |
| `(* … *)` | Attribut: eine Anweisung an die Synthese, kein Verilog-Verhalten. Icarus ignoriert es |
| `keep_hierarchy = "yes"` | diese Instanz nicht in die Umgebung auflösen |
| `mux4_case` | welcher Bauplan |
| `u_case` | Name des Exemplars, erscheint in `cells.rpt` als `…/u_core/u_case` |
| `.d(d)` | Port d des Moduls an die Leitung d des Kerns |

`u_mux2` bekommt einzelne Bits: `.d0(d[0])`, `.s(sel[0])`. Die Bitauswahl mit konstantem Index ist reine Verdrahtung.

**Z78, `assign y = {9'd0, y4_gate, y4_idx, y4_case, y4_tern, 2'b00, y2};`.** Verkettung mit `{ }`: Die Teile werden von links (MSB) nach rechts (LSB) aneinandergereiht. Breiten: 9 + 1 + 1 + 1 + 1 + 2 + 1 = **16**, genau die Breite von y. Stimmte die Summe nicht, füllte Verilog stillschweigend auf oder schnitte ab (L03). Darum lohnt das Nachzählen. y[2:1] sind für Stufe 2 reserviert (Gatterform des mux2 mit und ohne Konsensterm).

**Z79, `err`.** `(a != b) | (a != c) | (a != d)`: 1, sobald eine der drei anderen Varianten von `tern` abweicht. Drei Vergleiche genügen, denn sind b, c, d alle gleich a, sind sie auch untereinander gleich. Hardware: **1 × LUT4** (4 Eingänge). Bei x in einem der Werte ist auch `err` x (X-Tabelle).

**Z80–Z81, `aux` und `la`.** `aux` ist in Stufe 1 ungenutzt (0). `la` legt sel und alle fünf Ergebnisse auf die PMOD-Pins J13 für den Logikanalysator, die Reihenfolge wieder per Verkettung. `la[7]` (Trigger) kommt aus dem Gerüst.

## Gemessen

**Simulation** (`sim.sh`): `tb_mux` prüft alle 64 Kombinationen aus d und sel gegen ein rein arithmetisches Referenzmodell (`(dd >> ss) & 1`, ohne Mux-Konstrukte) – 64 × 8 Prüfungen = **512/512**.

**X-Tabelle** (Ausgabe von `tb_mux`, „physikalisch“ = was im Draht feststeht):

| d | sel | physikalisch | mux2 | tern | case | idx | gate |
| :-: | :-: | :-: | :-: | :-: | :-: | :-: | :-: |
| 1111 | xx | 1 | 1 | 1 | x | x | x |
| 0000 | xx | 0 | 0 | 0 | x | x | 0 |
| 0110 | xx | ? | x | x | x | x | x |
| 1100 | 1x | 1 | 0 | 1 | x | x | x |
| 0100 | 1x | ? | 0 | x | x | x | x |
| 0011 | x0 | ? | 1 | x | x | x | x |

(mux2 nimmt d0, d1 und sel[0] und hat deshalb eigene Werte.)

**Gegenproben:** `BUG_CASE` 32, `BUG_IDX` 64, `LATCH_CASE` 16 fehlgeschlagene Prüfungen. Die Zahlen folgen aus der Struktur des Fehlers:

| Fehler | betroffene sel | betroffene d je sel | falsche Vektoren | × 2 Prüfungen |
| :--- | :-: | :-: | :-: | :-: |
| BUG_CASE (1↔2) | 2 | 8 (d1 ≠ d2) | 16 | 32 |
| BUG_IDX (`~sel`) | 4 | 8 | 32 | 64 |
| LATCH_CASE | 1 (sel = 3) | 8 (d3 ≠ geklebter Wert 1) | 8 | 16 |

Jeder falsche Vektor bricht zwei Prüfungen: die der Variante und `err`.

**Vivado** (`cells.rpt`, impl_1):

| Instanz | Zellen |
| :--- | :--- |
| u_core/u_mux2 | 1 × LUT3 |
| u_core/u_tern, u_case, u_idx, u_gate | je 1 × LUT6 |
| u_core (err) | 1 × LUT4 |

WNS +2,240 ns bei 100 MHz (Build mit SNAP; davor +2,067 ns – Schwankung durch die Platzierung); der kritische Pfad liegt im Gerüst (Bitverteilung des Auto-Zählers → Trigger), nicht im Kern. 0 FDCE, 0 Latches. Seit diesem Build stehen die Zellzahlen als `EXPECT_CELLS` in `vivado/build.tcl`.

**Board:** Auto-Zähler über alle 6 Eingangsbits mit 100 MHz, etwa 1,49 × 10⁹ Schritte (jede Kombination rund 23 Millionen Mal): **ERR_CNT = 0**. Die kurzen Uneinigkeiten nach jedem Wechsel (Laufzeitunterschiede der Leitungen) sieht `err_r` nicht, weil es erst an der nächsten Taktflanke abtastet – dann ist alles eingeschwungen.

## Ein Messfehler, der kein Hardwarefehler war

Beim ersten Board-Test zeigte die Wahrheitstabelle im Dashboard bei laufendem Zähler falsche Zeilen, obwohl ERR_CNT = 0 war. Ursache: Das Backend las y (STATUS) und x (APPLIED) in **zwei** AXI-Zugriffen, die etwa 1 µs auseinanderliegen – dazwischen macht der Zähler bei 100 MHz rund 100 Schritte. Außerdem hinkt y_r einen Takt hinter x_r her.

Abhilfe: das Register **SNAP (0x3C)** = {x_d, y_r}. x_d ist x_r um einen Takt verzögert, also genau das x, aus dem y_r entstanden ist. Ein Lesezugriff liefert ein zusammengehöriges Paar. Die Testbench prüft das jetzt bei laufendem Zähler (und zählt zum Vergleich, wie oft getrennt gelesene Paare nicht passen: in der Simulation 20 von 20). Der Test entstand **vor** der Korrektur und scheiterte am alten Stand – eine Gegenprobe am echten Fehler.

Am Board nach dem Rebuild: 1,36 × 10⁹ Zählschritte, ERR_CNT = 0, und jede der 13 nachgeprüften Tabellenzeilen erfüllt die Mux-Regel.

Lehre: **Eine Messung kann falsch sein, während die Schaltung richtig ist.** Nicht atomare Lesevorgänge sind ein Klassiker – derselbe Fehler steckt in jedem 64-Bit-Zähler, den eine 32-Bit-CPU in zwei Hälften liest.

## Warum nicht anders: Alternativen im Überblick

| Schreibweise | Beispiel | Hardware | X bei sel | Bemerkung |
| :--- | :--- | :--- | :--- | :--- |
| `? :` verschachtelt | Z16 | 1 × LUT6 | genau | lesbar bis 4:1, danach unübersichtlich |
| `case` mit `default` | Z22 | 1 × LUT6 | pessimistisch | übersichtlich, `default` gegen Mismatch |
| `case` ohne `default`, vollständig | – | 1 × LUT6, kein Latch | **hält** den alten Wert | Mismatch: Simulation verhält sich wie ein Latch |
| `case` unvollständig | `LATCH_CASE` | Latch | hält | Fehler, Build-Check bricht ab |
| Index `d[sel]` | Z45 | 1 × LUT6 | pessimistisch | kürzeste Form, skaliert auf 16:1, 32:1 |
| UND-ODER | Z50 | 1 × LUT6 | wertabhängig | zeigt die Gatterstruktur, die es im Chip nicht gibt |
| `if … else if …` | `if (sel == 0) y = d[0]; else if …` | 1 × LUT6 | optimistisch: x fällt in den letzten `else`-Zweig | Prioritätskette; beim Mux unnötig und bei x gefährlich |
| Schieben | `y = d >> sel;` | 1 × LUT6 (Yosys) | x | funktioniert, weil y 1 Bit breit ist und nur Bit 0 übrig bleibt; versteckt die Absicht |
| One-hot-UND-ODER | `y = \|(d & oh);` mit `oh` = 0001, 0010, 0100, 1000 | LUTs | wertabhängig | spart die Dekodierung, wenn die Auswahl schon one-hot vorliegt |
| Tristate-Bus | `assign bus = en ? d : 1'bz;` | intern **keine** Tristates im 7-Series → Vivado macht einen Mux daraus | – | früher (TBUF in Virtex-II) echte Busleitungen |

## Vorhersage-Protokoll

| Punkt | Frage | Vorhersage | Ergebnis |
| :--- | :--- | :--- | :--- |
| P1 | Sind die vier mux4 für alle 64 Kombinationen gleich? X-Tabelle? | übersprungen, nachgerechnet | gleich (err = 0); X-Verhalten verschieden (Tabelle oben) |
| P2 | Fehlerzahl der Gegenproben | von Claude: 32 / 64 / 16 mit Begründung | 32 / 64 / 16 |
| P3 | Zellen je Instanz | von Claude: LUT3, 4 × LUT6, LUT4 | genau so |
| – | Dashboard-Tabelle bei laufendem Zähler | nicht vorhergesagt | falsche Zeilen → SNAP |

## Was man an diesem Beispiel über Verilog lernt

1. **Vier Schreibweisen, eine Hardware.** Die Synthese rechnet jede Beschreibung in eine Wahrheitstabelle um. Was im Code wie Gatter aussieht, ist im FPGA eine LUT.
2. **Eine LUT ist selbst ein Mux.** Eine LUT6 wählt mit ihren 6 Eingängen eine von 64 gespeicherten Zellen aus. Ein mux4 (6 Eingänge) passt darum genau hinein. Umgekehrt lässt sich jede Funktion als Mux-Baum schreiben (Shannon-Zerlegung) – deshalb bauen FPGAs auf LUTs.
3. **Die Simulation unterscheidet, was die Hardware nicht unterscheidet.** Bei x verhalten sich `? :`, `case`, Index und Gatterform verschieden. Genau ist `? :`, pessimistisch sind `case` und Index, optimistisch ist `if`. Pessimismus ist sicher, Optimismus kann Fehler (fehlender Reset) verstecken.
4. **`default` gehört in jeden kombinatorischen `case`.** Ohne ihn verhält sich die Simulation bei x wie ein Latch, auch wenn die Synthese keinen baut.
5. **Ein unvollständiger `case` erzeugt ein Latch.** Jeder Pfad durch einen kombinatorischen Block muss jedem Ausgang einen Wert geben.
6. **Breiten nachzählen.** Bei `{ … }` müssen die Teile zusammen genau die Zielbreite ergeben.
7. **Gegenproben zählen.** Die Zahl der Fehler einer absichtlichen Änderung folgt aus ihrer Struktur. Stimmt die Zahl, testet die Testbench wirklich, was sie soll.
8. **Synchron abtasten macht Glitches unschädlich.** `err` hat nach jedem Wechsel kurz falsche Werte, aber kein Flipflop sieht sie.
9. **Messungen prüfen wie Schaltungen.** Zusammengehörige Werte in einem Zugriff lesen (SNAP).
10. **Mux + Zähler = Serialisierer.** Schaltet ein Zähler `sel` weiter, gibt der Mux die Bits eines parallelen Worts nacheinander aus – das Prinzip von UART-Sender, SerDes und Multiplex-Anzeigen. Am Dashboard: d fest, „A“ nur bei sel.

## Kaputt-mach-Übungen

Jeweils vorher vorhersagen, dann ausprobieren, danach mit `git checkout` bzw. der Sicherung zurücksetzen.

1. In Z12 `s ? d0 : d1` schreiben. Wie viele der 512 Prüfungen scheitern? (Tipp: mux2 ist nur bei d0 ≠ d1 falsch.)
2. In Z35 `default: y = d[0];` statt `1'bx`. Ändert sich die Hardware? Ändert sich die X-Tabelle?
3. Die `default`-Zeile ganz löschen (Zweig 3 bleibt). Meldet `sim.sh` ein Latch? Was zeigt die X-Tabelle für `case`?
4. In Z72–Z76 alle `(* keep_hierarchy = "yes" *)` entfernen und bauen. Wie viele LUTs bleiben im Kern? Was passiert mit `err`? (Der Build-Check `EXPECT_CELLS` bricht dann ab – genau dafür ist er da.)
5. In Z78 `9'd0` durch `8'd0` ersetzen. Was meldet Icarus, und wohin verschiebt sich die Belegung?
6. `./scripts/sim.sh` mit `iverilog … -D BUG_CASE -D BUG_IDX` gleichzeitig: Ist die Fehlerzahl die Summe? Warum nicht?

## Mögliche Erweiterungen

- **Stufe 2 – Hazard messbar machen:** mux2 aus einzelnen Gattern (`g_inv`, `g_and2`, `g_or2`, je eine LUT mit DONT_TOUCH), einmal mit Konsensterm `d0 & d1`, dazu eine Verzögerungskette aus LUT1 im /sel-Pfad mit wählbarem Abgriff. Am DSLogic: Glitchbreite gegen Kettenlänge → Laufzeit je LUT + Leitung, Vergleich mit dem Ringoszillator aus Projekt 20.
- **Funktionshazard:** d und sel gleichzeitig ändern, Kette im d1-Pfad. Dann glitcht auch der Mux in einer LUT, und der Konsensterm hilft nicht – er behebt nur logische Hazards.
- **Breite Muxe:** mux8, mux16, mux32 mit `d[sel]`. Erwartung für Vivado: mux8 = 2 × LUT6 + MUXF7, mux16 = 4 × LUT6 + 2 × MUXF7 + MUXF8 (ein Slice), mux32 über zwei Slices. Yosys nimmt ohne Zusatzoption keine MUXF7/F8 (mux16 = 5 × LUT6) – ein Vergleich der beiden Werkzeuge lohnt.
- **Takt-Mux:** Zwischen zwei Takten mit einer LUT umschalten erzeugt verkürzte Pulse (*runt pulses*); `BUFGMUX_CTRL` schaltet glitchfrei um. Am J13 sichtbar.
- **Glitch-Zähler im Chip:** Der Ausgang der Gatterform taktet einen kleinen Zähler (über Gray-Code ins AXI-Taktgebiet). Experimentell, weil Glitches unter der Mindestpulsbreite des Flipflops liegen können.
- **Mux als Baustein größerer Strukturen:** Registerdatei einer CPU (Lesen = Mux), Barrel-Shifter (Schichten aus mux2), Datenpfad-Auswahl in der ALU aus 21. Und rückwärts: der Decoder in Projekt 23 als Gegenstück zum Mux.
