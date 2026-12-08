# 21_alu8_slice — `alu8_slice_core.v` und `alu4_slice.v` Zeile für Zeile

Ziel dieser Datei: verstehen, **was** jede Zeile tut, **warum** sie so geschrieben ist und **warum nicht anders**. Grundlage ist der Stand HW `0x21010000`. Zeilennummern beziehen sich auf `rtl/alu4_slice.v` (kurz **S**, also S29 = Zeile 29 der Scheibe) und `rtl/alu8_slice_core.v` (kurz **K**, K56 = Zeile 56 des Kerns). Den Überblick über Hierarchie, Flags und Register gibt [02](02_verilog_deep_dive.md); hier geht es um den Code selbst. Alle Beispielwerte in dieser Datei sind mit Icarus am echten Code nachgerechnet.

**Lesetipp:** Die beiden Quelltexte daneben öffnen, mit Zeilennummern (`cat -n rtl/alu4_slice.v` oder auf GitHub). Zahlen mit Präfix `0x` oder ohne Präfix in Tabellen wie `7F` sind hexadezimal, vierstellige Bitmuster wie `0111` sind binär.

## Grundidee in einem Satz

Die Scheibe `alu4_slice` kennt keine Opcodes, nur drei Betriebsarten (addieren, verknüpfen, rechts schieben). Der Kern `alu8_slice_core` übersetzt jeden der 16 Opcodes in wenige Steuersignale (B-Eingang, Cin, Einschub, Betriebsart) und baut aus den Ausgängen beider Scheiben die Flags. Genau diese Arbeitsteilung hatten 74181 (S-Leitungen, M) und Am2901.

Bildlich:

~~~
            op, cin                       a, b
              |                             |
      +-------v--------+                    |
      |  Kern: Dekoder |  bx, ci, ins, mode |
      |  (K30-K47)     +---------+----------+
      +----------------+         |
                    +------------v-----------+
    ins (oben) ---> |  u_hi: Bits 7..4       | ---> c8, c7, f_hi
                    +------------^-----------+
                     so_hi |     | c4
                    +------v-----+-----------+
                    |  u_lo: Bits 3..0       | <--- ci (unten)
                    +------------------------+ ---> so_lo, f_lo
              Flags N Z C V (K56-K61) aus c7, c8, so_lo, f_hi, z_hi, z_lo
~~~

Der Übertrag c4 läuft von unten nach oben, das Schiebebit `so_hi` von oben nach unten. Die Steuersignale gehen an beide Scheiben gleich.

## Teil 1: `alu4_slice.v`

### S1 — `` `timescale 1ns / 1ps ``

~~~verilog
`timescale 1ns / 1ps
~~~

Die Zeile hat zwei Zahlen. Die erste (`1ns`) ist die **Zeiteinheit**: `#1` in einer Testbench heißt dann „1 Nanosekunde warten“. Die zweite (`1ps`) ist die **Auflösung**: Der Simulator rundet alle Zeiten auf Pikosekunden. In dieser Scheibe gibt es gar kein `#`, sie ist reine Logik ohne Verzögerung. Die Zeile steht trotzdem da, aus einem Grund, der nur bei mehreren Dateien sichtbar wird:

- Eine `timescale` ist eine Compiler-Anweisung (das Backtick `` ` `` am Anfang). Sie gilt nicht nur für die eigene Datei, sondern bleibt in Kraft, bis die nächste `timescale` kommt, auch über Dateigrenzen.
- Eine Datei ohne eigene Angabe übernimmt also die der zuvor gelesenen Datei. Ändert sich die Reihenfolge der Dateien auf der Kommandozeile, ändert sich womöglich die Zeiteinheit. Icarus warnt in diesem Fall.
- Die Synthese ignoriert die Zeile vollständig. Hardware kennt keine „Nanosekunden im Code“, nur echte Laufzeiten der Gatter.

Darum die Regel im Projekt: **jede** `.v`-Datei beginnt mit derselben `timescale`.

### S2–S11 — Kopfkommentar

Der Kopfkommentar ist die Gebrauchsanweisung der Scheibe. Er sagt, was das Modul kann, was es **nicht** selbst entscheidet und auf welche Eigenschaften sich der Kern verlassen darf. Im Quelltext stehen Umlaute als `ue`, `ae`, `oe`, damit die Datei reines ASCII bleibt; manche Werkzeuge verschlucken sonst Sonderzeichen.

~~~verilog
// alu4_slice.v - 4-Bit-ALU-Scheibe, Verhaltensmodell (Stufe 1)
// Vorbild 74181 (Addierer + Logikmodus, P/G fuer 74182) und Am2901
// (Schiebeverbindung zum Nachbarn). Die Auswahl von B-Eingang, Cin und
// Einschub trifft der 8-Bit-Verbund; die Scheibe kennt nur drei Modi.
//   mode 0: Addierer  f = a + b + cin, cout, c3 (Uebertrag in Bit 3)
//   mode 1: Logik     lop 0 AND, 1 OR, 2 XOR, 3 NOT a
//   mode 2: rechts    f = {sr_in, a[3:1]}
// sr_out = a[0] in jedem Modus (Bit fuer die rechte Nachbarscheibe).
// p/g: Gruppen-Propagate/-Generate aus a, b; gelten unabhaengig vom Modus,
// im Addierer gilt cout == g | (p & cin).
~~~

Zeile für Zeile:

- **S2 „4-Bit-ALU-Scheibe, Verhaltensmodell (Stufe 1)“:** Die Scheibe verarbeitet 4 Bit. Zwei davon nebeneinander ergeben die 8-Bit-ALU. „Verhaltensmodell“ heißt: Der Code beschreibt, *was* herauskommen soll (`a + b`), nicht, aus welchen Gattern das gebaut ist. Die Synthese sucht die Gatter selbst aus. Stufe 2 ersetzt das durch ein Gattermodell.
- **S3 „Vorbild 74181 … P/G fuer 74182“:** Der 74181 war ab 1970 der Standardbaustein für eine 4-Bit-ALU; der 74182 ist der passende Übertrags-Vorausrechner für mehrere 74181. Damit der 74182 arbeiten kann, liefert jede Scheibe zwei Hilfssignale P und G (erklärt in S27–S33).
- **S3–S4 „Am2901 (Schiebeverbindung zum Nachbarn)“:** Der Am2901 (AMD, 1975) war eine 4-Bit-Scheibe für selbst gebaute Prozessoren. Er hat an beiden Enden Leitungen, über die beim Schieben ein Bit zur Nachbarscheibe wandert. Diese Idee stammt von dort; der 74181 hat sie nicht.
- **S4–S5 „Die Auswahl … trifft der 8-Bit-Verbund“:** Die Scheibe entscheidet **nicht**, ob subtrahiert oder hochgezählt wird. Das macht der Kern, indem er der Scheibe passende Eingänge gibt (zum Beispiel ~B statt B). Die Scheibe kennt nur drei Betriebsarten.
- **S6 `mode 0`:** Addieren: `f = a + b + cin`. Dazu zwei Überträge: `cout` aus dem obersten Bit heraus, `c3` in das oberste Bit hinein.
- **S7 `mode 1`:** Bitweise Logik, gewählt über `lop`: 0 = AND, 1 = OR, 2 = XOR, 3 = NOT a (B wird dabei nicht gebraucht).
- **S8 `mode 2`:** Um eine Stelle nach rechts schieben. Oben kommt `sr_in` herein, unten fällt `a[0]` heraus.
- **S9 `sr_out = a[0] in jedem Modus`:** Das unterste Bit geht immer zur rechten Nachbarscheibe, egal welcher Modus gerade gilt. Warum das wichtig ist, steht bei S35.
- **S10–S11 `p/g … cout == g | (p & cin)`:** Die beiden Hilfssignale werden immer berechnet. Im Addierer erfüllen sie eine feste Gleichung, die der Test prüft.

Abkürzungen in dieser Datei:

| Kürzel | Bedeutung |
| :--- | :--- |
| ALU | Arithmetic Logic Unit, Rechenwerk für Rechnen und Logik |
| Scheibe (Slice) | ein 4-Bit-Teil der ALU; mehrere nebeneinander ergeben die volle Breite |
| `a`, `b` | die beiden Operanden, je 4 Bit |
| `f` | Ergebnis der Scheibe (Function output, wie beim 74181) |
| `cin`, `cout` | Carry in / Carry out: Übertrag in die Scheibe hinein und aus ihr heraus |
| `c3` | Übertrag in Bit 3, also in das oberste Bit der Scheibe |
| `mode` | Betriebsart: 0 addieren, 1 Logik, 2 rechts schieben |
| `lop` | Logic Operation: welche Logikfunktion im Modus 1 |
| `sr_in`, `sr_out` | Shift Right in / out: Bit, das beim Rechtsschieben oben hereinkommt bzw. unten herausgeht |
| `p`, `g` | Propagate / Generate der ganzen Scheibe (S27–S33) |
| `z` | Zero: Ergebnis der Scheibe ist 0000 |
| AND, OR, XOR, NOT | UND, ODER, exklusives ODER, Negation |

### S12–S26 — Ports

~~~verilog
input  wire [1:0] mode,   // 0 Addierer, 1 Logik, 2 rechts schieben
input  wire [1:0] lop,    // welche Logikfunktion
output reg  [3:0] f,      // Ergebnis
output reg        cout, c3,
output wire       p, g, z, sr_out
~~~

**Was `wire` und `reg` wirklich bedeuten.** Verilog kennt zwei Arten von Signalen. Welche man nimmt, hängt nur davon ab, **wie** ein Signal seinen Wert bekommt, nicht davon, was später in Hardware entsteht:

| Typ | Bekommt seinen Wert durch | Verhalten in der Simulation |
| :--- | :--- | :--- |
| `wire` | `assign`, einen Modulausgang oder einen Port | eine Leitung: führt immer genau das, was gerade an ihr anliegt |
| `reg` | Zuweisung in einem `always`- oder `initial`-Block | eine Variable: behält den zuletzt zugewiesenen Wert, bis der Block ihr einen neuen gibt |

Der Name `reg` ist historisch. In den 1980er-Jahren stand er für „hält einen Wert“ im Simulator, nicht für ein Bauteil. Ob daraus ein Flipflop, ein Latch oder nur Gatter werden, entscheidet die Synthese am **Block**, in dem das Signal zugewiesen wird:

| So geschrieben | Ergebnis in Hardware |
| :--- | :--- |
| `always @(posedge clk) q <= d;` | Flipflop: übernimmt d nur an der Taktflanke |
| `always @(*)`, Signal bekommt in **jedem** Fall einen Wert | reine Gatter (Kombinatorik), kein Speicher |
| `always @(*)`, Signal bekommt in **einem** Fall keinen Wert | Latch: muss den alten Wert halten, also entsteht ein Speicher, meist ungewollt |

In `alu4_slice` gilt der zweite Fall: `f`, `cout` und `c3` werden in einem `always @(*)` zugewiesen, und zwar in jedem Zweig (Vorgabewerte in S38–S40). Deshalb müssen sie als `reg` deklariert sein, und trotzdem entsteht kein einziges Flipflop. `p`, `g`, `z` und `sr_out` kommen aus `assign` und sind deshalb `wire`. SystemVerilog hat wegen dieser ständigen Verwechslung den Typ `logic` eingeführt, der beides kann.

- **Zwei Steuereingänge statt eines Opcodes.** `mode` wählt die Betriebsart, `lop` die Logikfunktion. Der 74181 trennt genauso: M wählt Arithmetik oder Logik, S3–S0 die Funktion. So bleibt die Scheibe klein und für jeden Befehlssatz verwendbar.
- **`c3` als eigener Ausgang.** Der Kern braucht für V den Übertrag *in* das oberste Bit (c7 = c3 der oberen Scheibe). Ein echter 74181 hat diesen Ausgang nicht; deshalb berechnen Schaltungen mit 74181 V oft extern aus den Vorzeichenbits.

### S27–S28 — Bit-Propagate und Bit-Generate

~~~verilog
wire [3:0] pi = a ^ b;   // Bit i reicht einen Übertrag weiter
wire [3:0] gi = a & b;   // Bit i erzeugt selbst einen Übertrag
~~~

**Ausgangspunkt: schriftliches Addieren.** Beim Addieren von Hand rechnet man Spalte für Spalte von rechts nach links und trägt den Übertrag in die nächste Spalte. Im Binären ist es genauso. In Spalte i treffen drei Bits zusammen: `a[i]`, `b[i]` und der Übertrag `c[i]` aus der Spalte rechts davon. Heraus kommen das Summenbit und der Übertrag `c[i+1]` für die Spalte links.

**Die Frage hinter P und G:** Kann man schon an `a[i]` und `b[i]` allein ablesen, was mit dem Übertrag passiert, ohne `c[i]` zu kennen? Ja, es gibt genau drei Fälle:

| `a[i]` | `b[i]` | Fall | Übertrag nach links `c[i+1]` | `gi` | `pi` |
| :---: | :---: | :--- | :--- | :---: | :---: |
| 0 | 0 | **verschluckt** (kill) | immer 0, egal was von rechts kommt | 0 | 0 |
| 0 | 1 | **reicht weiter** (propagate) | genau das, was von rechts kommt | 0 | 1 |
| 1 | 0 | **reicht weiter** (propagate) | genau das, was von rechts kommt | 0 | 1 |
| 1 | 1 | **erzeugt** (generate) | immer 1, egal was von rechts kommt | 1 | 0 |

- **Generate `gi = a & b`:** Beide Bits sind 1, 1 + 1 = 10. Die Spalte erzeugt selbst einen Übertrag, auch ohne Hilfe von rechts.
- **Propagate `pi = a ^ b`:** Genau ein Bit ist 1. Die Spalte ergibt 1 + Übertrag: Kommt von rechts ein Übertrag, wird daraus 10 und er läuft weiter nach links; kommt keiner, bleibt es bei 1. Die Spalte ist wie ein offenes Tor.
- Daraus folgt die Grundgleichung jeder Übertragslogik:

~~~
c[i+1] = gi | (pi & c[i])     "Übertrag, wenn die Spalte einen erzeugt
                               oder einen von rechts weiterreicht"
~~~

**Beispiel 0111 + 0001** (7 + 1):

| Spalte i | 3 | 2 | 1 | 0 |
| :--- | :---: | :---: | :---: | :---: |
| `a[i]` | 0 | 1 | 1 | 1 |
| `b[i]` | 0 | 0 | 0 | 1 |
| Fall | verschluckt | weiter | weiter | **erzeugt** |
| Übertrag in die Spalte `c[i]` | 1 | 1 | 1 | 0 (cin) |
| Summenbit `pi ^ c[i]` | 1 | 0 | 0 | 0 |

Spalte 0 erzeugt den Übertrag, Spalten 1 und 2 reichen ihn weiter, Spalte 3 verschluckt ihn: Ergebnis 1000 = 8, kein `cout`. Man sieht: Wie weit ein Übertrag läuft, steht schon in der Zeile „Fall“, bevor irgendetwas addiert ist.

**Warum das nützlich ist.** Ein gewöhnlicher Addierer wartet Spalte für Spalte auf den Übertrag (Ripple, „Welle“): Bei 8 Bit muss ein Übertrag im schlimmsten Fall durch alle 8 Spalten laufen. Weil `pi` und `gi` **sofort** feststehen, kann eine eigene Schaltung (Carry-Lookahead, der 74182) die Überträge für alle Spalten gleichzeitig ausrechnen. Das ist die Grundlage von Stufe 3. S32–S33 fassen dasselbe für die ganze Scheibe zusammen: `p` = alle vier Spalten reichen weiter, `g` = die Scheibe erzeugt insgesamt einen Übertrag.

**Warum XOR für `pi` und nicht OR?** In manchen Büchern steht `pi = a | b`. Für den Übertrag ist das ebenfalls richtig: Der Unterschied liegt nur im Fall 1/1, und dort ist `gi = 1`, der Übertrag also sowieso 1. XOR hat einen Vorteil: Die drei Fälle schließen sich dann gegenseitig aus (nie `pi` und `gi` gleichzeitig 1), und das Summenbit ist einfach `pi ^ c[i]`. Mit OR bräuchte man dafür ein zusätzliches XOR.

### S29 — Die Summe, mit expliziten Breiten

~~~verilog
wire [4:0] sum = {1'b0, a} + {1'b0, b} + {4'd0, cin};
~~~

**Was die Zeile tut:** Sie addiert die beiden 4-Bit-Zahlen und den Übertrag von rechts. Das Ergebnis ist 5 Bit breit: Die unteren vier Bit sind das Summenergebnis, das oberste Bit ist der Übertrag nach links (`cout`). Warum 5 Bit? Die größte mögliche Summe ist 15 + 15 + 1 = 31 = `1_1111`, sie passt nur in 5 Bit.

**Beispiel** `a = 1011` (11), `b = 0110` (6), `cin = 1`: 11 + 6 + 1 = 18 = `1_0010`. Also `sum = 10010`, die Scheibe liefert `f = 0010` und `cout = 1`.

**Die Schreibweise im Einzelnen:**

| Teil | Bedeutung |
| :--- | :--- |
| `wire [4:0] sum` | ein 5-Bit-Signal namens `sum`, Bits 4 bis 0 |
| `= ...` in der Deklaration | Kurzform für `wire [4:0] sum; assign sum = ...;` |
| `{1'b0, a}` | Verkettung: eine 0 vor die 4 Bit von `a` gehängt, ergibt 5 Bit |
| `1'b0` | Zahlenformat: **1** Bit breit, **b**inär, Wert **0** |
| `{4'd0, cin}` | vier Nullen vor das 1-Bit-Signal `cin`, ergibt ebenfalls 5 Bit |
| `4'd0` | **4** Bit breit, **d**ezimal, Wert **0** |

**Warum `{1'b0, a}` statt einfach `a`?** Hier würde auch `a + b + cin` stimmen. Verilog erweitert nämlich vor dem Rechnen jeden Operanden auf die Breite des größten Beteiligten, und die linke Seite `sum` ist 5 Bit breit. Diese Regel heißt **Kontextbreite**. Sie hat eine Falle, und die ist der eigentliche Grund für die ausgeschriebene Form:

~~~verilog
wire [4:0] s = a + ~b + 1;   // FALSCH: ~b wird auf 5 Bit erweitert und DANN invertiert
~~~

Verilog macht aus `b = 0011` zuerst `0_0011` (5 Bit) und invertiert dann zu `1_1100`. Das zusätzliche Bit 4 ist jetzt 1 und verfälscht den Übertrag. Nachgeprüft mit Icarus: Der Übertrag ist in allen 512 Fällen falsch. Mit `{1'b0, ~b}` wird zuerst nur `b` invertiert (`1100`) und dann eine 0 davorgesetzt (`0_1100`), so wie gemeint. Diese Falle hat in der Entwicklung von Projekt 21 tatsächlich einen Fehler erzeugt, den erst die Testbench gefunden hat.

**Regel daraus:** Breiten immer sichtbar schreiben, auch wo es nicht nötig wäre. Dann muss man nie überlegen, ob die Kontextregel gerade hilft oder schadet.

### S30 — Hilfssumme für c3

~~~verilog
wire [3:0] low = {1'b0, a[2:0]} + {1'b0, b[2:0]} + {3'd0, cin};
~~~

**Was die Zeile tut:** Sie addiert nur die unteren drei Bit (`a[2:0]` heißt: Bits 2, 1 und 0 von `a`). Das Ergebnis ist 4 Bit breit, und dessen oberstes Bit `low[3]` ist genau der Übertrag, der aus Bit 2 in Bit 3 hineinläuft. Das ist `c3`.

**Wozu braucht man c3?** Für das Überlauf-Flag V des Kerns. V sagt, ob eine Rechnung **mit Vorzeichen** übergelaufen ist, und das erkennt man daran, dass der Übertrag **in** das oberste Bit und der Übertrag **aus** dem obersten Bit verschieden sind (Details bei K57). Für die obere Scheibe ist ihr Bit 3 das Bit 7 des ganzen Bytes, ihr `c3` heißt im Kern deshalb `c7`.

**Beispiel** (wie oben) `a = 1011`, `b = 0110`, `cin = 1`: untere drei Bit `011` + `110` + 1 = 3 + 6 + 1 = 10 = `1010`. Also `low[3] = 1`, es läuft ein Übertrag in Bit 3.

**Warum nicht anders?** Es geht billiger: Das Summenbit 3 ist `a[3] ^ b[3] ^ c3`. Stellt man das um, erhält man

~~~verilog
c3 = sum[3] ^ a[3] ^ b[3];   // gleichwertig, nur ein XOR statt eines zweiten Addierers
~~~

Im Beispiel: `sum[3] = 0`, `a[3] = 1`, `b[3] = 0`, also `c3 = 1`, dasselbe Ergebnis. Für alle 512 Eingaben nachgeprüft. Die Hilfssumme wurde trotzdem gewählt, weil sie direkt sagt, was gemeint ist („Übertrag aus den unteren drei Bit“), statt einen Rechentrick zu verlangen. Die Synthese erkennt die gemeinsamen Teile mit `sum` ohnehin und baut nichts doppelt. Im Gattermodell von Stufe 2 fällt c3 dann ganz von selbst als Zwischenübertrag ab.

### S32–S33 — Gruppen-Propagate und -Generate

~~~verilog
assign p = &pi;
assign g = gi[3] | (pi[3] & gi[2]) | (&pi[3:2] & gi[1]) | (&pi[3:1] & gi[0]);
~~~

S27–S28 haben für **jede einzelne Spalte** gesagt, ob sie einen Übertrag erzeugt (`gi`) oder weiterreicht (`pi`). S32–S33 machen dieselbe Aussage für die **ganze Scheibe** als Block von vier Spalten. So kann man vier Spalten wie eine einzige große Spalte behandeln.

**`p` = die ganze Scheibe reicht weiter.** Ein Übertrag von rechts kommt nur dann links wieder heraus, wenn **jede** der vier Spalten ihn weiterreicht. `&pi` ist das **Reduktions-UND**: ein `&` vor einem Vektor verknüpft alle seine Bits miteinander, `&pi` ist also `pi[3] & pi[2] & pi[1] & pi[0]`.

**`g` = die Scheibe erzeugt selbst einen Übertrag.** Das passiert, wenn irgendeine Spalte einen erzeugt **und** alle Spalten links davon ihn bis zum Ausgang weiterreichen. Die vier Terme der Formel sind genau diese vier Möglichkeiten:

| Term | Bedeutung |
| :--- | :--- |
| `gi[3]` | Spalte 3 erzeugt selbst einen Übertrag; er ist sofort draußen |
| `pi[3] & gi[2]` | Spalte 2 erzeugt, Spalte 3 reicht weiter |
| `&pi[3:2] & gi[1]` | Spalte 1 erzeugt, Spalten 3 und 2 reichen weiter |
| `&pi[3:1] & gi[0]` | Spalte 0 erzeugt, Spalten 3, 2 und 1 reichen weiter |

`&pi[3:2]` ist wieder das Reduktions-UND, diesmal nur über die Bits 3 und 2.

**Damit gilt für die ganze Scheibe:**

~~~
cout = g | (p & cin)      dieselbe Form wie c[i+1] = gi | (pi & c[i]) für eine Spalte
~~~

**Drei Beispiele:**

| `a` | `b` | `pi` | `gi` | `p` | `g` | `cout` | Kontrolle |
| :---: | :---: | :---: | :---: | :---: | :---: | :--- | :--- |
| 0111 | 0001 | 0110 | 0001 | 0 | 0 | 0, egal welcher `cin` | 7 + 1 (+1) ≤ 15 |
| 1001 | 0111 | 1110 | 0001 | 0 | 1 | 1, egal welcher `cin` | 9 + 7 = 16 |
| 1010 | 0101 | 1111 | 0000 | 1 | 0 | gleich `cin` | 10 + 5 + cin = 15 oder 16 |

Im zweiten Beispiel erzeugt Spalte 0 den Übertrag, und die Spalten 1 bis 3 reichen ihn durch: letzter Term der Formel. Im dritten Beispiel erzeugt keine Spalte etwas, aber alle reichen weiter: Die Scheibe ist ein offenes Tor für `cin`.

**Warum das wichtig ist.** Der 74182 bekommt von jeder Scheibe nur `p` und `g` und rechnet daraus den Übertrag in die nächste Scheibe aus, **ohne** abzuwarten, bis die untere Scheibe fertig addiert hat. Bei zwei Scheiben spart das wenig, bei acht Scheiben (32 Bit) sehr viel. Das prüft `tb_alu4_slice` für alle Eingaben (`cout == g | (p & cin)`) und wird in Stufe 3 gemessen.

**Warum unabhängig vom Modus?** `p` und `g` hängen nur an `a` und `b`, nicht an `mode`. Ein echter 74182 sitzt außen an den Leitungen und weiß nicht, was die Scheibe gerade tut. Im Logikmodus sind `p`/`g` deshalb bedeutungslos, aber harmlos: Der Kern liest im Logikmodus keinen Übertrag. Bei `AND F0, 3C` zeigt das Dashboard zum Beispiel `G_hi = 1`, obwohl gar nicht addiert wird.

### S34 — Null-Erkennung je Scheibe

~~~verilog
assign z = (f == 4'd0);
~~~

**Was die Zeile tut:** `f == 4'd0` vergleicht das Ergebnis mit 0000. Ein Vergleich liefert in Verilog immer 1 Bit: 1 für wahr, 0 für falsch. Also ist `z = 1` genau dann, wenn alle vier Ergebnisbits 0 sind.

**Was dahinter an Hardware steckt:** ein NOR über vier Bit, also „keines der Bits ist 1“. Man könnte es auch so schreiben: `assign z = ~|f;` (`|f` ist das Reduktions-ODER, `~` die Negation). Der Vergleich mit 0 ist leichter zu lesen und ergibt dieselbe Schaltung.

**Wichtig:** Geprüft wird das **Ergebnis** `f`, nicht die Eingänge, und zwar in jedem Modus. Darum stimmt Z auch nach AND, Schieben oder NOT.

**Vom Halbbyte zum Byte:** Der Kern verbindet beide `z` mit UND (`z_hi & z_lo`, K61): Das Byte ist null, wenn beide Hälften null sind. Beim 74181 ging das ohne zusätzliches Gatter: Sein Ausgang A=B ist ein **Open-Collector**-Ausgang, der nur nach 0 ziehen, aber nicht aktiv 1 liefern kann. Verbindet man solche Ausgänge mehrerer Bausteine miteinander und mit einem Widerstand nach Plus, ist die Leitung nur dann 1, wenn **alle** loslassen. Das ist ein UND aus reinem Draht (Wired-AND).

### S35 — `sr_out = a[0]`

~~~verilog
assign sr_out = a[0];
~~~

**Was die Zeile tut:** Sie gibt das unterste Bit des Eingangs `a` nach außen. Beim Rechtsschieben fällt genau dieses Bit unten heraus; über `sr_out` wandert es in die rechte Nachbarscheibe (dort kommt es oben über `sr_in` wieder herein) oder, bei der untersten Scheibe, ins C-Flag.

**Warum aus `a` und nicht aus dem Ergebnis `f`?** Das ist die wichtigste Eigenschaft dieser Zeile. Zwischen den beiden Scheiben laufen Signale in **beide** Richtungen:

~~~
u_lo --- c4 (Übertrag) -------------> u_hi       von unten nach oben
u_lo <-- so_hi (Schiebebit) --------- u_hi       von oben nach unten
~~~

Wäre `sr_out` aus `f` abgeleitet, entstünde ein Kreis: `u_lo` berechnet c4, damit rechnet `u_hi` sein `f`, daraus käme `sr_out`, das geht zurück an `u_lo`, das sein `f` neu rechnet, und so weiter. Ein solcher Kreis ohne Flipflop heißt **kombinatorische Schleife**. Er kann schwingen oder einen Zustand festhalten wie ein Latch. Vivado meldet ihn als Fehler, und Simulatoren können sich darin endlos drehen.

Weil `sr_out` nur von `a` abhängt, und `a` ein Eingang ist, der nicht vom Ergebnis abhängt, gibt es keinen Kreis. Zusätzlich ist `sr_out` in **jedem** Modus gültig, auch beim Addieren: Es ist einfach ein Draht von `a[0]` nach außen, ganz ohne Logik.

### S37–S58 — Der Verhaltensblock

~~~verilog
always @(*) begin
    f    = 4'd0;                 // S38  Vorgabewerte
    cout = 1'b0;                 // S39
    c3   = 1'b0;                 // S40
    case (mode)                  // S41
        2'd0: begin              // S42  Addierer
            f    = sum[3:0];
            cout = sum[4];
            c3   = low[3];
        end
        2'd1: begin              // S47  Logik
            case (lop)
                2'd0: f = a & b;
                2'd1: f = a | b;
                2'd2: f = a ^ b;
                default: f = ~a;
            endcase
        end
        2'd2: f = {sr_in, a[3:1]};   // S55  rechts schieben
        default: f = 4'd0;           // S56  mode 3, unbenutzt
    endcase
end
~~~

Dieser Block ist das Herz der Scheibe: ein Multiplexer, der je nach `mode` eines von drei Ergebnissen auswählt. Zeile für Zeile:

**S37 `always @(*) begin`**
- `always` heißt: Dieser Block wird immer wieder ausgeführt, nicht nur einmal.
- `@(...)` ist die **Empfindlichkeitsliste**: Der Block läuft jedes Mal neu, wenn sich eines der dort genannten Signale ändert.
- `*` heißt: „alle Signale, die im Block gelesen werden“. Das sind hier `mode`, `lop`, `a`, `b`, `sum`, `low` und `sr_in`. Der Simulator stellt die Liste selbst zusammen.
- Früher schrieb man die Liste von Hand, etwa `@(a or b or mode)`. Fehlt dabei ein Signal (zum Beispiel `sr_in`), rechnet die Simulation mit einem alten Wert weiter, die Hardware aber nicht: Simulation und Chip verhalten sich verschieden. `@(*)` gibt es seit Verilog-2001 und verhindert genau diesen Fehler.

**S38–S40, Vorgabewerte**
- Bevor der `case` entscheidet, bekommt jedes Ausgangssignal einen Wert: `f = 0`, `cout = 0`, `c3 = 0`.
- Die Zuweisung mit `=` heißt **blockierend**: Die Zeilen werden der Reihe nach ausgeführt, eine spätere Zuweisung überschreibt eine frühere. Im Addiermodus wird `f = 4'd0` also sofort durch `f = sum[3:0]` ersetzt.
- Der Zweck: Jedes Signal hat in **jedem** Fall einen Wert. Im Logikmodus zum Beispiel weist der `case` `cout` gar nicht zu; ohne S39 hätte `cout` dort keinen neuen Wert. Für die Synthese heißt „kein neuer Wert“: den alten behalten. Dazu braucht es Speicher, also baut sie ein **Latch** (siehe die Tabelle bei S12–S26). Der Build-Check `Latches = 0` würde dann abbrechen.
- Nebeneffekt, auf den sich der Kern verlässt: Im Logik- und Schiebemodus sind `cout` und `c3` garantiert 0. Darauf bauen K56–K57 (C und V) auf.

**S41 `case (mode)`**
- Vergleicht `mode` nacheinander mit den Werten der Zweige und führt den ersten passenden aus. In Hardware wird daraus ein Multiplexer: Alle drei Ergebnisse (Summe, Logik, Schieben) werden gleichzeitig berechnet, `mode` wählt nur aus, welches nach `f` durchkommt.
- `2'd0` ist der Wert 0 als 2-Bit-Zahl, passend zur Breite von `mode`.

**S42–S46, Addierer (`mode 0`)**
- `begin … end` fasst mehrere Anweisungen zu einem Zweig zusammen (wie geschweifte Klammern in C).
- `f = sum[3:0]` nimmt die unteren vier Bit der Summe, `cout = sum[4]` das fünfte, `c3 = low[3]` den Übertrag in Bit 3. Die eigentliche Rechnung steckt schon in S29–S30; hier wird nur ausgewählt.

**S47–S54, Logik (`mode 1`)** mit einem zweiten `case` über `lop`:

| `lop` | Zeile | Funktion | Beispiel `a = 1100`, `b = 1010` |
| :---: | :--- | :--- | :---: |
| 0 | `f = a & b` | UND: 1, wo beide 1 sind | 1000 |
| 1 | `f = a \| b` | ODER: 1, wo mindestens eines 1 ist | 1110 |
| 2 | `f = a ^ b` | XOR: 1, wo sie verschieden sind | 0110 |
| 3 (`default`) | `f = ~a` | NOT: jedes Bit von `a` umgedreht, `b` egal | 0011 |

- Die Operatoren `&`, `|`, `^`, `~` wirken **bitweise**: Bit 0 mit Bit 0, Bit 1 mit Bit 1 usw. Es gibt keinen Übertrag zwischen den Bits, darum bleibt `cout` auf dem Vorgabewert 0.
- **Warum `default` statt `2'd3`?** Bei zwei Bit gibt es zwar nur vier Werte. In der Simulation kann `lop` aber auch `x` (unbekannt) oder `z` (nicht getrieben) sein, etwa direkt nach dem Start. `default` fängt auch diese Fälle, und es ist sicher, dass jeder Fall abgedeckt ist.

**S55, rechts schieben (`mode 2`)**
- `{sr_in, a[3:1]}` ist eine **Verkettung**: oben das Bit `sr_in`, darunter die Bits 3, 2, 1 von `a`. Bit 0 von `a` fehlt; es fällt heraus und geht über `sr_out` (S35) weiter.
- Beispiel: `a = 1011`, `sr_in = 1` ergibt `f = 1_101` = `1101`, und `sr_out = 1`.
- **Warum nicht `f = a >> 1`?** Der Operator `>>` schiebt oben immer eine 0 nach. Der Kern will aber je nach Befehl 0 (LSR), das Vorzeichenbit (ASR) oder das Carry (ROR) einschieben, und zwischen den Scheiben das Bit der Nachbarscheibe. Mit der Verkettung entscheidet der Kern über `sr_in`, was hereinkommt.

**S56, `default: f = 4'd0`**
- `mode = 3` wird nie benutzt. Der Zweig ist trotzdem da, damit der `case` vollständig ist: Simulation und Hardware tun garantiert dasselbe, auch bei einem unerwarteten Wert. Wegen S38 wäre er streng genommen überflüssig; er macht die Absicht aber ausdrücklich sichtbar.

## Teil 2: `alu8_slice_core.v`

### K1–K9 — Kopfkommentar

~~~verilog
// alu8_slice_core.v - 8-Bit-ALU aus zwei alu4_slice (Stufe 1, Ripple zwischen den Scheiben)
// Opcodes wie 04_alu_8bit. Fast alles laeuft ueber den Addierer der Scheiben,
// umgeschaltet werden nur B-Eingang und Cin (wie die S-Leitungen des 74181):
//   ADD B,0  ADC B,cin  SUB ~B,1  SBC ~B,cin  LSL A,0  ROL A,cin
//   INC 00,1  DEC FF,0  PASS 00,0
// LSR/ASR/ROR ueber die Rechtsverbindung (Einschub 0 / A7 / cin), C = A0.
// V = c7 ^ c8 der oberen Scheibe, bei LSL/ROL maskiert (wie 04).
// upd = Schreibmaske N Z C V (Spalte "Betroffene Flags" der Spezifikation 04).
~~~

Zeile für Zeile:

- **K2 „aus zwei alu4_slice … Ripple zwischen den Scheiben“:** Der Kern setzt zwei Scheiben zusammen. „Ripple“ (Welle) heißt: Der Übertrag der unteren Scheibe läuft in die obere, die obere wartet also auf die untere. Gegenstück ist der Lookahead aus Stufe 3.
- **K3 „Opcodes wie 04_alu_8bit“:** Dieselben 16 Befehlsnummern und Flags wie im früheren Projekt 04. Deshalb kann 04 als Referenz im Test dienen.
- **K3–K4 „umgeschaltet werden nur B-Eingang und Cin“:** Die Grundidee: Der Addierer bleibt immer derselbe, nur was hineingeht, ändert sich.
- **K5–K6 die Kurzformen:** Jede Angabe heißt „B-Eingang, Cin“. `SUB ~B,1` bedeutet: An den B-Eingang kommt `~B` (B invertiert), Cin ist 1. `LSL A,0` heißt: An den B-Eingang kommt **A** selbst, also wird A + A gerechnet. `INC 00,1`: B-Eingang 00, Cin 1, also A + 1.
- **K7:** Die drei Rechtsschiebe-Befehle laufen nicht über den Addierer, sondern über die Schiebeverbindung. Oben wird je nach Befehl 0, A7 oder cin eingeschoben; das herausfallende A0 wird zum C-Flag.
- **K8:** Das V-Flag kommt aus zwei Überträgen der oberen Scheibe; bei LSL und ROL wird es abgeschaltet („maskiert“), weil die Spezifikation von 04 es so festlegt.
- **K9:** `upd` sagt, welche Flags dieser Befehl verändern darf. In der Spezifikation von 04 steht das in der Spalte „Betroffene Flags“.

Abkürzungen im Kern:

| Kürzel | Bedeutung |
| :--- | :--- |
| `op` | Opcode, die 4-Bit-Befehlsnummer 0 bis F |
| `r` | Result, das 8-Bit-Ergebnis |
| N, Z, C, V | Negative (Bit 7 gesetzt), Zero (Ergebnis 0), Carry (Übertrag ohne Vorzeichen), oVerflow (Überlauf mit Vorzeichen) |
| `upd` | Update-Maske: welche Flags eine CPU nach diesem Befehl übernehmen würde |
| `h` | Half carry, der Übertrag zwischen den Scheiben (C4) |
| `bx` | der B-Eingang, wie er wirklich an den Scheiben ankommt (B, ~B, A, 00 oder FF) |
| `ci` | Carry in der unteren Scheibe |
| `ins` | Insert, das Bit, das beim Rechtsschieben oben in die obere Scheibe kommt |
| `vmask` | schaltet V ab (LSL, ROL) |
| c4, c7, c8 | Überträge in Bit 4, in Bit 7 und aus Bit 7 heraus |
| `so_lo`, `so_hi` | Shift out der unteren bzw. oberen Scheibe |
| `_lo`, `_hi` | untere Scheibe (Bits 3–0) bzw. obere Scheibe (Bits 7–4) |

### K10–K21 — Ports

~~~verilog
module alu8_slice_core (
    input  wire [7:0] a,
    input  wire [7:0] b,
    input  wire [3:0] op,
    input  wire       cin,
    output wire [7:0] r,
    output wire [3:0] flags,   // {N, Z, C, V}
    output reg  [3:0] upd,     // {N, Z, C, V}
    output wire       h,       // Uebertrag zwischen den Scheiben (C4)
    output wire       p_lo, g_lo, p_hi, g_hi,
    output wire       z_lo, z_hi
);
~~~

- **K10 `module … (`:** Beginn der Moduldefinition. Alles bis `endmodule` (K62) gehört dazu. Die Liste in Klammern sind die Anschlüsse nach außen, wie die Pins eines Bausteins.
- **K11–K14, Eingänge:** zwei 8-Bit-Operanden, der 4-Bit-Opcode und ein einzelnes Bit `cin` (das Carry, das von außen kommt, zum Beispiel das C-Flag einer CPU für ADC). Alle Eingänge sind `wire`, weil sie von außen getrieben werden.
- **K15 `r`:** das Ergebnis, 8 Bit.
- **K16 `flags`** als ein 4-Bit-Vektor `{N, Z, C, V}` statt vier einzelner Leitungen: Die Reihenfolge ist dieselbe wie im FLAGS-Register und in 04. Der AXI-Teil kann den Vektor deshalb unverändert ins Register schreiben, ohne Bits umzusortieren.
- **K17 `upd` als `output reg`:** `upd` bekommt seinen Wert im selben `always`-Block wie die Dekodierung (K31–K45), muss also `reg` sein. Wie bei der Scheibe entsteht trotzdem kein Register.
- **K18 `h` = C4:** der Übertrag zwischen den Scheiben, also von Bit 3 nach Bit 4. Das ist genau das **Half-Carry-Flag** des Intel 8080 und des Z80 (dort H bzw. AC). Diese CPUs brauchen es für den Befehl `DAA` (Decimal Adjust Accumulator): Rechnet man mit BCD-Zahlen, bei denen jedes Halbbyte eine Dezimalziffer 0–9 ist, korrigiert `DAA` das Ergebnis, wenn ein Halbbyte über 9 gelaufen ist, und dafür muss es wissen, ob aus dem unteren Halbbyte ein Übertrag kam. Hier fällt das Signal ohne eigene Logik ab, weil die Scheibengrenze genau dort liegt.
- **K19–K20 `p_lo` … `z_hi`:** Propagate, Generate und Zero beider Scheiben. Sie gehen ins Dashboard (die Scheibenansicht zeigt sie) und später zum 74182 in Stufe 3. Für das 8-Bit-Ergebnis braucht der Kern nur `z_lo` und `z_hi` selbst (für Z).

### K22 — `localparam`

~~~verilog
localparam [1:0] M_ADD = 2'd0, M_LOG = 2'd1, M_SHR = 2'd2;
~~~

**Was die Zeile tut:** Sie gibt den drei Betriebsarten der Scheibe Namen. Statt `mode = 2'd2` steht im Code `mode = M_SHR` („Modus Shift Right“). Das macht den Code lesbar und verhindert Tippfehler bei Zahlen.

Drei Möglichkeiten gibt es in Verilog, Konstanten zu benennen, und warum es hier `localparam` ist:

| Form | Wirkung | Warum nicht / warum |
| :--- | :--- | :--- |
| `` `define M_SHR 2'd2 `` | Textersetzung vor dem Übersetzen, gilt global für alle danach gelesenen Dateien | Kann in einer anderen Datei mit gleichem Namen kollidieren; der Fehler zeigt sich dann an ganz anderer Stelle |
| `parameter M_SHR = 2'd2` | gilt im Modul, kann aber beim Einbauen von außen überschrieben werden | Die Kodierung muss zu `alu4_slice` passen; niemand soll sie von außen ändern können |
| `localparam M_SHR = 2'd2` | gilt nur im Modul, von außen nicht änderbar | **gewählt** |

- **`[1:0]`** gibt die Breite an: 2 Bit, genau wie `mode`. So vergleicht `mode == M_SHR` (K56) zwei gleich breite Werte, und die Kontextregel aus S29 kann nicht zuschlagen.
- **`M_ADD = 0` ist bewusst gewählt.** Der Vorgabewert in K31 ist dann „Addierer“. PASS (A + 0) und alle Rechenbefehle brauchen deshalb keine eigene Zuweisung von `mode`.

### K24–K28 — Interne Signale

~~~verilog
reg  [7:0] bx;
reg        ci, ins, vmask;
reg  [1:0] mode;
wire [3:0] f_lo, f_hi;
wire       c4, c8, c7, so_lo, so_hi, c3_lo;
~~~

Signale, die nur innen gebraucht werden, also keine Anschlüsse nach außen.

- **K24–K26, `reg`:** `bx`, `ci`, `ins`, `vmask`, `mode` bekommen ihre Werte im `always`-Block der Dekodierung (K30–K47), deshalb `reg`. In Hardware ist das ein Multiplexer pro Signal, gesteuert von `op`.
- **K27–K28, `wire`:** Diese Signale werden von den Ausgängen der beiden Scheiben getrieben (K49–K54), deshalb `wire`.
- **Die Namen c4, c7, c8** sind aus Sicht des ganzen Bytes gewählt: c4 = Übertrag **in** Bit 4 (zwischen den Scheiben), c7 = Übertrag **in** Bit 7, c8 = Übertrag **aus** Bit 7 heraus. Für die obere Scheibe ist c7 ihr eigenes `c3`. Mit diesen Namen lesen sich die Flag-Formeln K56–K57 so, wie man sie im Lehrbuch findet.
- **`c3_lo`** ist der Übertrag in Bit 3 der unteren Scheibe. Er wird angeschlossen, aber nirgends gelesen; die Synthese entfernt die zugehörige Logik. Er steht da, damit beide Instanzen alle Ports gleich verbinden. Ein offen gelassener Port sähe aus wie ein Versehen, und manche Werkzeuge warnen dann.

### K30–K47 — Die Dekodierung

~~~verilog
always @(*) begin
    bx = b; ci = 1'b0; ins = 1'b0; vmask = 1'b0; mode = M_ADD; upd = 4'b1100;
    case (op)
        4'h0: begin                         upd = 4'b1111; end
        4'h1: begin ci = cin;               upd = 4'b1111; end
        4'h2: begin bx = ~b; ci = 1'b1;     upd = 4'b1111; end
        4'h3: begin bx = ~b; ci = cin;      upd = 4'b1111; end
        4'h4, 4'h5, 4'h6, 4'h7: mode = M_LOG;
        4'h8: begin bx = a; vmask = 1'b1;   upd = 4'b1110; end
        4'h9: begin mode = M_SHR;           upd = 4'b1110; end
        4'hA: begin mode = M_SHR; ins = a[7]; upd = 4'b1110; end
        4'hB: begin bx = a; ci = cin; vmask = 1'b1; upd = 4'b1110; end
        4'hC: begin mode = M_SHR; ins = cin; upd = 4'b1110; end
        4'hD: begin bx = 8'h00; ci = 1'b1;  upd = 4'b1111; end
        4'hE: begin bx = 8'hFF;             upd = 4'b1111; end
        default: bx = 8'h00;                // 4'hF PASS: A + 0 + 0
    endcase
end
~~~

Das ist der **Befehlsdekoder**: Er übersetzt die Befehlsnummer `op` in die sechs Steuersignale. Er rechnet selbst nichts.

**K31, Vorgabewerte.** Wie in der Scheibe bekommt jedes Signal zuerst einen Wert, damit kein Latch entsteht. Dazu kommt ein zweiter Nutzen: Jeder `case`-Zweig nennt nur, was **anders** ist als die Vorgabe. Die Vorgabe beschreibt „addiere A + B ohne Carry, N und Z dürfen sich ändern“:

| Vorgabe | Bedeutung |
| :--- | :--- |
| `bx = b` | B unverändert an die Scheiben |
| `ci = 1'b0` | kein Carry von außen |
| `ins = 1'b0` | beim Rechtsschieben oben eine 0 |
| `vmask = 1'b0` | V nicht abschalten |
| `mode = M_ADD` | Addierer |
| `upd = 4'b1100` | Bits {N, Z, C, V} = {1, 1, 0, 0}: nur N und Z werden übernommen |

**Die Schreibweise der Zahlen:** `4'h2` heißt 4 Bit breit, **h**exadezimal, Wert 2. `8'hFF` ist 8 Bit, Wert FF = 255. `4'b1110` ist 4 Bit, binär. Die Breite steht immer dabei, damit sie zur Breite des Signals passt.

**Was jeder Opcode einstellt** (Striche = Vorgabewert, im jeweiligen Modus ohne Wirkung):

| OP | Befehl | mode | bx | ci | ins | vmask | upd | Rechnung |
| :---: | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| 0 | ADD | ADD | B | 0 | – | 0 | NZCV | A + B |
| 1 | ADC | ADD | B | cin | – | 0 | NZCV | A + B + cin |
| 2 | SUB | ADD | ~B | 1 | – | 0 | NZCV | A + ~B + 1 = A − B |
| 3 | SBC | ADD | ~B | cin | – | 0 | NZCV | A − B − (1 − cin) |
| 4–7 | AND OR XOR NOT | LOG | B | – | – | 0 | NZ | `lop = op[1:0]` |
| 8 | LSL | ADD | A | 0 | – | 1 | NZC | A + A = A << 1 |
| 9 | LSR | SHR | – | – | 0 | – | NZC | 0 → A7 … A0 → C |
| A | ASR | SHR | – | – | A7 | – | NZC | Vorzeichen bleibt |
| B | ROL | ADD | A | cin | – | 1 | NZC | A + A + cin |
| C | ROR | SHR | – | – | cin | – | NZC | cin → A7 … A0 → C |
| D | INC | ADD | 00 | 1 | – | 0 | NZCV | A + 1 |
| E | DEC | ADD | FF | 0 | – | 0 | NZCV | A + FF = A − 1 |
| F | PASS | ADD | 00 | 0 | – | 0 | NZ | A + 0 |

Die einzelnen Fälle, jeweils mit einem nachgerechneten Beispiel:

**ADD und ADC (K33, K34).** ADD ändert nur `upd`, alles andere ist schon die Vorgabe. ADC nimmt zusätzlich `cin` als Carry: So addiert man Zahlen, die breiter als 8 Bit sind, Byte für Byte, und das Carry des unteren Bytes geht ins obere. Beispiel `ADD 7F + 01` = 80: Ergebnis −128 mit Vorzeichen, deshalb N = 1 und V = 1, aber C = 0.

**SUB (K35): A − B = A + ~B + 1.** Im Zweierkomplement ist −B dasselbe wie „alle Bits von B umdrehen und 1 addieren“. Das Umdrehen (`~b`) heißt **Einerkomplement**, die fehlende 1 kommt über `ci = 1'b1`. So rechnet derselbe Addierer auch Subtraktionen; einen Subtrahierer gibt es nicht. Beispiel `05 − 03`: `bx = ~03 = FC`, und 05 + FC + 1 = 1_02. Ergebnis 02, und das herausfallende Bit c8 = 1 wird zu C = 1. Umgekehrt `03 − 05`: 03 + FA + 1 = 0_FE, Ergebnis FE (= −2), C = 0. **C = 1 heißt also „kein Borgen“**, C = 0 heißt „es musste geborgt werden“. Das ist die Konvention von 6502 und ARM. Projekt 11 und x86 machen es genau umgekehrt (C = 1 heißt Borgen), siehe [02](02_verilog_deep_dive.md).

**SBC (K36): `ci = cin` statt 1.** Mit der Konvention „C = kein Borgen“ ist ein gesetztes Carry genau die +1, die SUB braucht. Rechnet man eine 16-Bit-Subtraktion, macht man unten SUB und oben SBC mit dem C des unteren Bytes: Kam unten kein Borgen (C = 1), rechnet oben ein normales SUB; kam eines (C = 0), wird oben 1 weniger. Beispiel `SBC 05 − 03` mit cin = 0: 05 + FC + 0 = 1_01, Ergebnis 01, also 5 − 3 − 1.

**Logik (K37): `4'h4, 4'h5, 4'h6, 4'h7: mode = M_LOG;`** Mehrere Werte, durch Komma getrennt, teilen sich einen Zweig. Welche Logikfunktion, entscheidet `lop = op[1:0]` an den Scheiben (K49, K52): Die Opcodes 4–7 haben in den unteren zwei Bits genau 00, 01, 10, 11, also AND, OR, XOR, NOT in der Reihenfolge von S48–S52. Die Opcode-Tabelle von 04 ist so angelegt, dass das Dekodieren fast nichts kostet. Echte CPUs sind voll solcher Zuordnungen. Beispiel mit `A = F0`, `B = 3C`: AND 30, OR FC, XOR CC, NOT 0F.

**LSL (K38): `bx = a`, also A + A.** Eine Zahl zu verdoppeln heißt, sie um eine Stelle nach links zu schieben. Das herausfallende Bit 7 ist der Übertrag c8 und wird automatisch C. Beispiel `LSL C0` = 1_80: Ergebnis 80, C = 1. Ein eigener Linksschieber ist unnötig; der 74181 kennt diese Funktion als „A plus A“.

**`vmask` bei LSL und ROL.** Rechnerisch liefert A + A ein V, wenn sich das Vorzeichenbit ändert, zum Beispiel bei `LSL 40` = 80. Die Spezifikation von 04 sagt aber: LSL und ROL verändern V nicht. Darum schaltet `vmask = 1` das V ab, und `upd = 1110` sagt zusätzlich, dass V nicht übernommen wird. Der 68000 macht es anders: Sein ASL meldet in V, ob sich das Vorzeichen geändert hat. Beides ist eine Festlegung, keine Notwendigkeit.

**ROL (K41): wie LSL, aber `ci = cin`.** Unten wird das Carry eingeschoben, oben fällt Bit 7 ins Carry. So rotiert man über mehrere Bytes. Beispiel `ROL 81` mit cin = 1: 81 + 81 + 1 = 1_03, Ergebnis 03, C = 1.

**LSR, ASR, ROR (K39, K40, K42): `mode = M_SHR` und `ins`.** Ein Addierer kann nur nach links schieben, denn der Übertrag läuft nach oben. Für rechts gibt es die eigene Schiebeverbindung. Der Kern legt nur fest, was oben in die obere Scheibe hineinkommt:

| Befehl | `ins` | Beispiel | Ergebnis | C |
| :--- | :--- | :--- | :--- | :---: |
| LSR (logisch) | 0 | `31` = 0011_0001 | `18` = 0001_1000 | 1 |
| ASR (arithmetisch) | `a[7]` | `90` = 1001_0000 | `C8` = 1100_1000 | 0 |
| ROR (rotieren) | `cin` | `31` mit cin = 1 | `98` = 1001_1000 | 1 |

ASR schiebt das Vorzeichenbit nach, damit eine negative Zahl negativ bleibt: 90 = −112, C8 = −56, also eine Division durch 2. ROR ist ein Rotieren **durch** das Carry, wie beim 6502.

**INC (K43) und DEC (K44).** INC: `bx = 00`, `ci = 1`, also A + 0 + 1. DEC: `bx = FF`, `ci = 0`, also A + FF. FF ist im Zweierkomplement −1, deshalb ist A + FF = A − 1. Hier ist **kein** ~B im Spiel. Die Flags an den Grenzen:

| Befehl | A | Ergebnis | N | Z | C | V |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| INC | 7F | 80 | 1 | 0 | 0 | 1 |
| INC | FF | 00 | 0 | 1 | 1 | 0 |
| DEC | 00 | FF | 1 | 0 | 0 | 0 |
| DEC | 80 | 7F | 0 | 0 | 1 | 1 |

Bei DEC ist C nur bei A = 00 gleich 0 (dort wird geborgt), V nur bei A = 80 gesetzt. Bei INC ist V genau bei A = 7F gesetzt, C bei A = FF.

**PASS (K45): `default: bx = 8'h00;`.** A + 0 + 0 liefert A unverändert; Z und N stimmen von selbst, C und V sind 0. PASS ist der einzige Fall ohne eigene `upd`-Zuweisung, deshalb gilt die Vorgabe NZ. `default` statt `4'hF` fängt zusätzlich unbekannte Werte (`x`) in der Simulation ab.

**Warum `case` und nicht `if … else if`?** Alle Fälle schließen sich gegenseitig aus. `case` beschreibt einen Multiplexer, bei dem kein Fall Vorrang hat. Eine `if`-Kette würde eine Rangfolge beschreiben („erst prüfen, ob ADD, sonst ob ADC …“), die es hier nicht gibt, und sie liest sich bei 16 Fällen schlechter.

### K49–K54 — Die zwei Instanzen

~~~verilog
alu4_slice u_lo (.a(a[3:0]), .b(bx[3:0]), .cin(ci), .mode(mode), .lop(op[1:0]),
                 .sr_in(so_hi), .f(f_lo), .cout(c4), .c3(c3_lo), .p(p_lo), .g(g_lo),
                 .z(z_lo), .sr_out(so_lo));
alu4_slice u_hi (.a(a[7:4]), .b(bx[7:4]), .cin(c4), .mode(mode), .lop(op[1:0]),
                 .sr_in(ins), .f(f_hi), .cout(c8), .c3(c7), .p(p_hi), .g(g_hi),
                 .z(z_hi), .sr_out(so_hi));
~~~

**Was die Zeilen tun:** Sie bauen zwei Exemplare („Instanzen“) des Moduls `alu4_slice` ein und verdrahten sie. `alu4_slice` ist der Modulname (der Bauplan), `u_lo` und `u_hi` sind die Namen der beiden Exemplare (wie zwei Bausteine gleichen Typs auf einer Platine). Das Präfix `u_` ist eine verbreitete Konvention für „unit“.

**Benannte Anschlüsse.** `.a(a[3:0])` heißt: Der Port `a` der Scheibe wird mit dem Signal `a[3:0]` des Kerns verbunden. Links vom Klammerpaar steht der Port-Name der Scheibe, in der Klammer das Signal des Kerns. Die Alternative wäre, nur die Signale in der richtigen Reihenfolge aufzuzählen. Bei 13 Ports wäre eine Verwechslung kaum zu sehen und würde trotzdem fehlerfrei übersetzen. Mit Namen meldet das Werkzeug einen Tippfehler sofort.

**Wie die beiden Scheiben verbunden sind:**

| Port | `u_lo` (Bits 3–0) | `u_hi` (Bits 7–4) | Bedeutung |
| :--- | :--- | :--- | :--- |
| `a`, `b` | `a[3:0]`, `bx[3:0]` | `a[7:4]`, `bx[7:4]` | jede Scheibe bekommt ihr Halbbyte |
| `cin` | `ci` vom Dekoder | `c4` = `cout` von `u_lo` | **Übertragskette**, von unten nach oben |
| `sr_in` | `so_hi` = `sr_out` von `u_hi` | `ins` vom Dekoder | **Schiebekette**, von oben nach unten |
| `mode`, `lop` | gleich | gleich | beide tun immer dasselbe |
| `cout` | `c4` | `c8` | Übertrag aus der Scheibe |
| `c3` | `c3_lo` (unbenutzt) | `c7` | Übertrag in das oberste Bit |
| `sr_out` | `so_lo` → C-Flag | `so_hi` → `u_lo` | herausfallendes Bit |

**Beispiel `SUB 05 − 03`** durch beide Scheiben verfolgt (`bx = FC`, `ci = 1`):
- `u_lo`: 5 + C + 1 = 18 = `1_0010`, also `f_lo = 2`, `c4 = 1`.
- `u_hi`: 0 + F + c4 = 0 + 15 + 1 = 16 = `1_0000`, also `f_hi = 0`, `c8 = 1`. In die oberste Stelle lief ebenfalls ein Übertrag: `c7 = 1`.
- Ergebnis `r = 02`, C = c8 = 1, V = c7 ^ c8 = 0.

**Die Übertragskette ist der Ripple.** `u_hi` kann erst fertig rechnen, wenn `c4` von `u_lo` feststeht. Genau so sind zwei 74181 ohne 74182 verbunden. In Stufe 3 tritt an diese Stelle der Lookahead: c4 wird dann aus `g_lo | (p_lo & ci)` berechnet, statt abgewartet.

**Die Schiebekette läuft andersherum**, ohne Schleife (siehe S35). Beispiel `LSR 31`: `u_hi` gibt `so_hi = a[4] = 1` nach unten, `u_lo` rechnet damit `f_lo = {1, 000} = 1000`, und `so_lo = a[0] = 1` wird C.

**Warum zwei Instanzen und keine Schleife?** Verilog kann mit `generate for` beliebig viele Instanzen in einer Schleife erzeugen. Bei zwei Scheiben wäre die Schleife länger als der ausgeschriebene Code, und die beiden Enden sind ohnehin Sonderfälle: unten `ci`, oben `ins`, nur oben c7/c8 für die Flags. Bei 16 oder 32 Bit wäre `generate for` mit einem Vektor für die Überträge die richtige Form.

### K56–K57 — C und V

~~~verilog
wire c_flag = (mode == M_SHR) ? so_lo : c8;   // M_LOG: c8 = 0
wire v_flag = (c7 ^ c8) & ~vmask;             // ausserhalb M_ADD: c7 = c8 = 0
~~~

**Die Schreibweise:** `wire c_flag = …;` ist eine Kurzform für `wire c_flag; assign c_flag = …;`. Der Operator `bedingung ? x : y` heißt **Bedingungsoperator** (wie in C): ist die Bedingung wahr, gilt `x`, sonst `y`. In Hardware ist das ein 2:1-Multiplexer.

**K56, das Carry C hat zwei Quellen:**
- Beim Rechtsschieben (`mode == M_SHR`) ist C das Bit, das unten herausgefallen ist: `so_lo`, also A0.
- Sonst ist C der Übertrag aus Bit 7: `c8`. Das deckt alle Rechenbefehle ab und auch LSL/ROL, denn dort ist c8 genau das links herausgeschobene A7.
- Bei den Logikbefehlen ist `c8` immer 0, weil die Scheibe im Logikmodus `cout = 0` setzt (Vorgabe in S39). Deshalb braucht die Logik keinen eigenen Fall. Der Kommentar `// M_LOG: c8 = 0` hält diese Abhängigkeit fest: Ändert jemand die Vorgabe in der Scheibe, schlägt die Testbench an.

**K57, das Überlauf-Flag V.** Ein Überlauf mit Vorzeichen liegt genau dann vor, wenn der Übertrag **in** das Vorzeichenbit (c7) und der Übertrag **aus** ihm heraus (c8) verschieden sind. Warum? Das Vorzeichenbit ist Bit 7. Kommt ein Übertrag hinein, aber keiner heraus, hat sich aus zwei positiven Zahlen ein gesetztes Bit 7 ergeben: Das Ergebnis ist fälschlich negativ geworden. Kommt keiner hinein, aber einer heraus, ist aus zwei negativen Zahlen fälschlich eine positive geworden. In beiden Fällen ist c7 ≠ c8, und `c7 ^ c8` (XOR) ist genau dann 1.

| Rechnung | c7 | c8 | V | Deutung |
| :--- | :---: | :---: | :---: | :--- |
| `7F + 01` = 80 | 1 | 0 | 1 | 127 + 1 ergibt −128: Überlauf |
| `FF + 01` = 00 | 1 | 1 | 0 | −1 + 1 = 0: richtig, nur C = 1 |
| `05 − 03` = 02 | 1 | 1 | 0 | richtig |
| `80 − 01` (DEC 80) = 7F | 0 | 1 | 1 | −128 − 1 ergibt +127: Überlauf |

Es gibt eine gleichwertige Form, die man oft im Lehrbuch findet: „beide Operanden haben dasselbe Vorzeichen, das Ergebnis ein anderes“. Bei SUB müsste man dafür das invertierte B betrachten. Die Übertragsform gilt dagegen für jede Rechnung über den Addierer ohne Sonderfall.

- `& ~vmask` schaltet V bei LSL und ROL ab.
- Außerhalb des Addierers (Logik, Schieben) sind `c7` und `c8` laut S38–S40 gleich 0, also ist auch V = 0. Der Kommentar dokumentiert das.

### K59–K61 — Ausgänge

~~~verilog
assign r     = {f_hi, f_lo};
assign h     = c4;
assign flags = {f_hi[3], z_hi & z_lo, c_flag, v_flag};
~~~

- **K59 `r = {f_hi, f_lo}`:** Die Verkettung setzt das Byte aus zwei Halbbytes zusammen. Was zuerst steht, kommt nach oben: `f_hi` bildet die Bits 7–4, `f_lo` die Bits 3–0. Vertauscht man die beiden, ist das Ergebnis byteweise verdreht, und der Fehler fällt im Test sofort auf.
- **K60 `h = c4`:** reicht den Übertrag zwischen den Scheiben als Half-Carry nach außen (siehe K18). Beispiel `ADD 3C + 0F` = 4B: C + F läuft in der unteren Scheibe über, deshalb h = 1, obwohl das ganze Byte keinen Übertrag hat (C = 0).
- **K61 `flags`**, Bit für Bit:

| Bit | Ausdruck | Flag | Bedeutung |
| :---: | :--- | :--- | :--- |
| 3 | `f_hi[3]` | N | oberstes Ergebnisbit = Vorzeichen im Zweierkomplement |
| 2 | `z_hi & z_lo` | Z | beide Halbbytes null, also das ganze Byte (siehe S34) |
| 1 | `c_flag` | C | aus K56 |
| 0 | `v_flag` | V | aus K57 |

`r == 8'd0` wäre für Z gleichwertig. Die Scheibenform zeigt, wie man es mit Bausteinen macht, und liefert Z je Scheibe fürs Dashboard.

**Kein Flag kommt aus einem eigenen Rechenwerk.** Alles fällt aus dem Addierer oder der Schiebekette ab (c7, c8, so_lo, f_hi, z_lo, z_hi). Deshalb ist der Kern kleiner als die flache Referenz `alu8_ref`, die C als Vergleich und V als Bereichsprüfung rechnet: 60 gegen 87 LUTs in Vivado (Messung in [02](02_verilog_deep_dive.md)).

## Warum nicht anders: Alternativen im Überblick

| Alternative | Wie sähe das aus | Was sich ändern würde | Warum nicht hier |
| :--- | :--- | :--- | :--- |
| Flach, ein `case` mit `r = a + b`, `r = a - b`, … | eine Zeile pro Befehl | kürzer, sofort lesbar | Gibt es als `alu8_ref`. Zeigt keine Scheiben, kein c4/c7, keine P/G für Stufe 3; jedes Flag braucht eigene Logik, darum größer (87 statt 60 LUTs). |
| Ein Addierer ohne Scheiben | `assign {c8, r} = a + bx + ci;` | weniger Code | c4, c7 und P/G/Z je Scheibe fehlen; Stufe 2 und 3 hätten keine Schnittstelle zum Austauschen. |
| Opcode direkt in die Scheibe | Scheibe bekommt `op` statt `mode`/`lop` | Kern wird kleiner | Die Scheibe wäre an diesen Befehlssatz gebunden. Der 74181 trennt bewusst Funktion (S, M) von Befehl. |
| Schiebeoperatoren | `r = a >> 1`, `r = a << 1` | geläufiger | `>>` füllt immer mit 0; der Kern will 0, A7 oder cin einschieben. Linksschieben über den Addierer liefert C ohne Zusatzlogik. |
| SystemVerilog | `always_comb`, `logic`, `enum`, `unique case` | Werkzeug prüft mehr (z. B. warnt `always_comb` bei Latches) | Projektstandard ist Verilog-2001 für Icarus, Yosys und netlistsvg; 04 und 11 sind ebenfalls Verilog-2001. |
| Empfindlichkeitsliste von Hand | `always @(a or b or op)` | – | Ein vergessenes Signal lässt Simulation und Hardware auseinanderlaufen; `@(*)` ist seit Verilog-2001 die sichere Form. |
| Keine Vorgabewerte | jeder Zweig weist alle 6 Signale zu | gleiche Hardware | 13 Zweige × 6 Signale = 78 Zuweisungen; ein vergessenes Signal erzeugt ein Latch. |

## Was man an diesem Beispiel über Verilog lernt

1. **`reg` ist ein Sprachtyp, kein Flipflop.** Er sagt nur, dass das Signal in einem `always`-Block zugewiesen wird. Ob ein Speicher entsteht, entscheidet allein die Form des Blocks: Taktflanke ergibt Flipflop, vollständiges `@(*)` ergibt Gatter, unvollständiges `@(*)` ein Latch.
2. **Kombinatorik sauber schreiben:** `always @(*)`, blockierend `=`, zuerst Vorgabewerte für alle Ausgänge, jeder `case` mit `default`. Dann entsteht kein Latch, und Simulation und Hardware stimmen überein.
3. **Breiten immer sichtbar machen** (`{1'b0, a}`, `4'd0`, `8'hFF`), besonders bei `~` und `-`. Verilog erweitert vor der Operation auf die Breite des ganzen Ausdrucks, und das kann ein Ergebnis unbemerkt verfälschen.
4. **Mit Steuersignalen arbeiten statt mit Opcodes.** Ein Modul tut etwas (die Scheibe: addieren, verknüpfen, schieben), ein anderes entscheidet, was getan wird (der Kern). Das hält beide klein, austauschbar und einzeln testbar.
5. **Kombinatorische Schleifen vermeiden**, auch wenn Signale in beide Richtungen laufen: Signale, die zurückgehen, nur aus Eingängen ableiten (`sr_out = a[0]`), nie aus Ergebnissen.
6. **Flags aus vorhandenen Signalen ablesen** (c7, c8, A0), statt sie getrennt zu berechnen. Das spart Logik und macht Sonderfälle seltener.
7. **Erschöpfend testen, wo es geht.** Jede Behauptung hier ist durch eine Testbench gedeckt (`tb_alu4_slice`, `tb_alu8_slice`). Bei 8 Bit kann man alle 2 Millionen Eingaben durchprobieren, statt zu überlegen, ob ein Fall fehlt.
