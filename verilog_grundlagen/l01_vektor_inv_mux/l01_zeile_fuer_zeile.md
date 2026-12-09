# L01 – Zeile für Zeile

Dateien: `l01.v` (sha256 `b2457a78…`), `tb_l01.v` (`2496f139…`). Erklärt wird jede Zeile, was daraus in Hardware wird, wie sich Simulation und Synthese unterscheiden und welche Alternativen es gibt. Die Synthese-Angaben stammen aus Yosys 0.33 mit `synth_xilinx -family xc7` (dieselbe 7er-Familie wie der Zynq-7020); Vivado kann im Detail anders zählen.

## l01.v – das Lernmodul

~~~verilog
 1  // l01.v - Lektion 1: Vektor, Inverter (~), Auswahl (? :)
 2  module l01 (
 3      input  wire [3:0] x,   // 4 Leitungen x[3] x[2] x[1] x[0]
 4      input  wire       s,   // 1 Leitung
 5      output wire [3:0] y,
 6      output wire [3:0] z,
 7      output wire [3:0] w
 8  );
 9      assign y = ~x;          // jede der 4 Leitungen invertiert
10      assign z = s ? y : x;   // s = 1 -> y, s = 0 -> x
11      assign w = s ? 4'b1010 : 4'b1000;   // zwei feste Muster
12  endmodule
~~~

### Zeile 1: Kommentar

`//` bis Zeilenende ist Kommentar, `/* … */` geht über mehrere Zeilen. Kommentare verschwinden beim Übersetzen vollständig. Ausnahme in manchen Werkzeugen: Kommentare der Form `// synthesis translate_off` steuern die Synthese. Das ist veraltet; heute nimmt man dafür `` `ifdef `` (L06).

### Zeile 2 und 8: Modulkopf

`module l01 ( … );` beginnt einen **Bauplan**. Der Name `l01` ist der Typ, nicht ein Exemplar; Exemplare entstehen erst durch Instanziierung (`l01 dut (…)` in der TB). Die Klammer enthält die Ports im **ANSI-Stil** (Richtung, Typ und Breite direkt in der Liste, seit Verilog-2001).

Alternative, ältere Schreibweise (Verilog-1995), die man in alten Quellen noch sieht:

~~~verilog
module l01 (x, s, y, z, w);
    input  [3:0] x;
    input        s;
    output [3:0] y, z, w;
~~~

Gleiche Hardware, aber jeder Port steht zweimal da – Fehlerquelle. Für neue Module immer ANSI-Stil.

### Zeile 3: `input wire [3:0] x`

| Teil | Bedeutung |
| :--- | :--- |
| `input` | Richtung: wird von außen getrieben, im Modul nur gelesen |
| `wire` | Netz: speichert nichts, zeigt den Wert des Treibers. Bei Ports ist `wire` der Standard und könnte entfallen |
| `[3:0]` | Vektor aus 4 Bit, links MSB (Index 3), rechts LSB (Index 0) |
| `x` | Name |

Hardware: 4 Eingangspins bzw. 4 Netze. Yosys setzt am Top-Level je Bit einen `IBUF` (Eingangspuffer) ein; in einem Untermodul entfällt das.

Horizont: Schreibt man `input [3:0] x` ohne `wire`, ist es dasselbe. Gefährlich ist etwas anderes: ein **Tippfehler in einem Signalnamen** im Modulrumpf erzeugt in Verilog stillschweigend ein neues 1-Bit-`wire` (implizites Netz). Gegenmittel: `` `default_nettype none `` am Dateianfang – dann ist jedes nicht deklarierte Signal ein Fehler. In 22 lohnt sich das.

### Zeile 4: `input wire s`

Ohne Breitenangabe ist ein Signal **1 Bit** breit. `s` steuert alle Umschalter.

### Zeile 5–7: Ausgänge `y`, `z`, `w`

`output wire` heißt: Das Modul treibt den Wert, und zwar mit `assign`. Würde man `z` in einem `always`-Block zuweisen, müsste der Port `output reg [3:0] z` heißen (L02). Das `reg` ist dabei kein Flipflop, sondern nur die Verilog-Regel „in `always` zugewiesen“.

Die letzte Portzeile (Zeile 7) hat **kein Komma**. Ein Komma dort ist ein Syntaxfehler (Icarus: `Superfluous comma in port declaration list`) – häufigster Fehler beim Erweitern einer Portliste.

### Zeile 9: `assign y = ~x;`

- `assign` = dauernd bestehende Verbindung (continuous assignment), kein einmal ausgeführter Befehl.
- `~` = bitweises NICHT. Es wirkt auf jedes Bit für sich: `y[3] = ~x[3]`, …, `y[0] = ~x[0]`.
- Hardware: 4 Inverter. Yosys zeigt sie als 4 Zellen `INV`; im FPGA wird ein Inverter meist in die nachfolgende LUT eingerechnet und kostet dann nichts. Nur weil `y` hier selbst ein Ausgang ist, bleibt er sichtbar.

Nicht verwechseln:

| Operator | Wirkung | Beispiel mit x = 0011 |
| :--- | :--- | :--- |
| `~x` | bitweise invertieren, Ergebnis 4 Bit | 1100 |
| `!x` | logisches NICHT, Ergebnis 1 Bit: 1 nur wenn x == 0 | 0 |
| `-x` | Zweierkomplement (Negation) | 1101 |

### Zeile 10: `assign z = s ? y : x;`

`? :` ist der **Bedingungsoperator**: Bedingung `s`, bei 1 der linke Wert `y`, bei 0 der rechte `x`. Bei einem Vektor sind das 4 Umschalter nebeneinander, alle am selben `s`.

Was die Synthese daraus macht, ist lehrreich. Yosys meldet:

~~~
z[0] = s ^ x[0]   ...   z[3] = x[3] ^ s
~~~

Denn `s ? ~x : x` ist logisch dasselbe wie `x XOR s`. Die Synthese baut also keinen Multiplexer, sondern je Bit eine **LUT2** mit der XOR-Tabelle. Merke: Verilog beschreibt das **Verhalten**; welche Gatter entstehen, entscheidet das Werkzeug.

Simulation bei `s = x`: Beide Zweige werden berechnet und Bit für Bit verglichen; gleich → dieser Wert, verschieden → `x` (Ergebnis aus L01 Zeile 6).

Alternativen für dieselbe Funktion:

| Schreibweise | Hardware | Simulation bei s = x | Einschätzung |
| :--- | :--- | :--- | :--- |
| `assign z = s ? y : x;` | 4 × LUT2 | bitweise genau (x nur wo nötig) | Standard für 2:1-Auswahl |
| `always @(*) if (s) z = y; else z = x;` | gleich | `if` nimmt den else-Zweig → z = x, **kein** `x` | X-optimistisch, versteckt Fehler |
| `always @(*) case (s) 1'b1: z = y; 1'b0: z = x; endcase` | gleich (mit `default`) | kein Zweig passt → z behält alten Wert | ohne `default` droht ein Latch (L02) |
| `assign z = (y & {4{s}}) \| (x & {4{~s}});` | gleich | UND-ODER-Logik, ähnlich genau wie `? :` | Gatterform, Thema in 22 und L03 |
| `assign z = x ^ {4{s}};` | gleich | genau | kürzer, aber die Absicht „Auswahl“ ist nicht mehr lesbar |

Die `if`-Zeile wurde mit Icarus geprüft: bei `s = x` und `x = 0011` liefert sie `0011`.

### Zeile 11: `assign w = s ? 4'b1010 : 4'b1000;`

- `4'b1010` ist ein **Literal**: 4 Bit breit, `'b` binär, Wert 1010. Andere Basen: `'h` hex, `'d` dezimal, `'o` oktal. `4'hA` ist dasselbe wie `4'b1010`.
- Ohne Breite (`'b1010` oder `10`) nimmt Verilog mindestens 32 Bit an und schneidet beim Zuweisen ab – funktioniert, kann aber bei Vergleichen und Verkettungen (L03) überraschen.

Synthese: Yosys erkennt, dass nur Bit 1 von `s` abhängt, und baut **keine einzige LUT**:

~~~
w = { 2'h2, s, 1'h0 }      also  w[3] = 1, w[2] = 0, w[1] = s, w[0] = 0
~~~

Drei Bits sind Konstanten, ein Bit ist einfach ein Draht von `s`. Genau deshalb ergibt die Simulation bei `s = x` das Muster `10x0`: Nur das Bit, das in Hardware am Draht `s` hängt, wird unbekannt. Simulation und Synthese erzählen hier dieselbe Geschichte.

### Zeile 12: `endmodule`

Schließt den Bauplan. Kein Semikolon dahinter.

### Bilanz der Synthese

| Zelle | Anzahl | Herkunft |
| :--- | :-: | :--- |
| IBUF | 5 | x[3:0], s |
| INV | 4 | y = ~x |
| LUT2 | 4 | z = x ^ s |
| OBUF | 12 | y, z, w je 4 Bit |

## tb_l01.v – die Testbench

~~~verilog
 1  // tb_l01.v - legt Werte an, wartet 1 ns, gibt aus
 2  module tb_l01;
 3      reg  [3:0] x;
 4      reg        s;
 5      wire [3:0] y, z, w;
 6      integer    n;
 7      l01 dut (.x(x), .s(s), .y(y), .z(z), .w(w));
 8      initial begin
 9          s = 1'b0;
10          for (n = 0; n < 4; n = n + 1) begin
11              x = n; #1;
12              $display("s=%b x=%b  y=%b  z=%b  w=%b", s, x, y, z, w);
13          end
14          s = 1'b1; x = 4'b0011; #1;
15          $display("s=%b x=%b  y=%b  z=%b  w=%b", s, x, y, z, w);
16          s = 1'bx; x = 4'b0011; #1;
17          $display("s=%b x=%b  y=%b  z=%b  w=%b", s, x, y, z, w);
18          $finish;
19      end
20  endmodule
~~~

### Zeile 1: „wartet 1 ns“ – stimmt das?

Nicht ganz. Ohne `` `timescale `` ist die Zeiteinheit in Icarus **1 s**; die Abschlusszeile zeigt `$finish called at 6 (1s)`. Für eine reine Logik-TB ist die Einheit egal, nur die Reihenfolge zählt. Mit `` `timescale 1ns/1ps `` vor `module` wäre `#1` eine Nanosekunde. Achtung: Steht `timescale` nur in einer Datei, warnt Icarus mit `-Wall` für die anderen – deshalb lassen die Lektionen es weg.

### Zeile 2: `module tb_l01;`

Modul **ohne Ports**. Niemand instanziiert es, deshalb wird es zum obersten Modul (Top) der Simulation. Eine TB ist nie synthetisierbar und muss es auch nicht sein.

### Zeile 3–4: `reg` für die Treiber

`x` und `s` bekommen im `initial`-Block Werte, also müssen sie `reg` sein. `reg` heißt hier „Variable, die ihren Wert hält“ – kein Flipflop. Wichtig für L01c: Ein `reg`, dem noch nie etwas zugewiesen wurde, ist `x`.

### Zeile 5: `wire` für die Messpunkte

`y`, `z`, `w` werden vom Prüfling getrieben. Die TB liest sie nur. Ein `reg` wäre hier falsch, weil ein Instanzausgang nur an ein Netz angeschlossen werden darf.

### Zeile 6: `integer n;`

32-Bit-Zahl **mit Vorzeichen**, nur für die Simulation. Alternativen: `reg [31:0] n;` (ohne Vorzeichen) oder in SystemVerilog `int n`. Für 0 … 3 würden 2 Bit reichen, aber dann wäre `n < 4` nie falsch: nach 3 kommt `2'b11 + 1 = 2'b00` – Endlosschleife. Ein klassischer Fehler, deshalb ist `integer` hier die sichere Wahl.

### Zeile 7: Instanziierung

`l01 dut (.x(x), …);` – Bauplan `l01`, Exemplar `dut`, Ports **per Name** verbunden: `.port(signal)`. Alternative **per Position**:

~~~verilog
l01 dut (x, s, y, z, w);
~~~

Kürzer, aber vertauschte Reihenfolge fällt nicht auf, solange die Breiten passen. In 22 und L05 immer per Name. Fehlt ein Port in der Liste, ist er offen: ein Eingang ist dann `z`, ein Ausgang unbenutzt. Icarus warnt mit `-Wall` bei offenen Eingängen (`dangling input port … floating`), bei offenen Ausgängen nicht.

### Zeile 8: `initial begin`

Ein Ablauf, der zur Zeit 0 einmal startet. `begin … end` fasst mehrere Anweisungen zusammen. Darin gilt: Zeile für Zeile, und die Zeit läuft nur bei `#` oder `@` weiter.

Horizont: Im FPGA ist `initial` nicht ganz bedeutungslos. Vivado akzeptiert `initial q = 0;` für ein Register und setzt damit dessen Einschaltwert (INIT-Bit im Bitstream). Ablaufsteuerung mit `#` ist dagegen nie synthetisierbar.

### Zeile 9: `s = 1'b0;`

Startwert setzen, ohne Wartezeit. Bis zum ersten `#` passiert in der Schaltung noch nichts Sichtbares; die `assign` reagieren erst, wenn der `initial`-Block Zeit verstreichen lässt.

### Zeile 10: `for (n = 0; n < 4; n = n + 1)`

Wie in C, aber ohne `n++` (gibt es erst in SystemVerilog). In einer TB ist das eine echte Schleife über die Zeit. In synthetisierbarem Code dagegen wird eine `for`-Schleife **ausgerollt**: Sie beschreibt mehrere parallele Kopien, keine Abfolge (Thema L04/L05).

### Zeile 11: `x = n; #1;`

- `x = n` weist 32 Bit an 4 Bit zu: Die oberen 28 Bit werden **stillschweigend abgeschnitten**. Bei n = 0 … 3 harmlos. Geprüft: `x = 5'b10111` ergibt `0111`, `x = -1` ergibt `1111`.
- `#1` lässt eine Zeiteinheit verstreichen. Erst jetzt werten die `assign` die neuen Werte aus (Delta-Zyklen, siehe GRUNDLAGEN F3).

Ohne `#1` würde `$display` sofort drucken – mit den **alten** Werten von y, z, w.

### Zeile 12: `$display(…)`

Druckt sofort, an genau dieser Stelle im Ablauf. Platzhalter: `%b` binär, `%h` hex, `%d` dezimal, `%0d` ohne führende Leerzeichen, `%t` Zeit. Alternativen:

| Befehl | Wann druckt er? | Einsatz |
| :--- | :--- | :--- |
| `$display` | sofort | Standard in Lektions-TBs |
| `$strobe` | am Ende des Zeitschritts, nach allen `<=` | wenn im selben Zeitschritt noch FFs schalten |
| `$monitor` | automatisch bei jeder Änderung eines Arguments | schneller Überblick, aber unübersichtlich bei vielen Signalen |
| `$dumpfile`/`$dumpvars` | schreibt eine VCD-Datei für GTKWave | Signalverläufe als Grafik |

### Zeile 13: `end`

Ende des Schleifenrumpfs. Nach der Schleife hat `n` den Wert 4.

### Zeile 14–17: zwei Einzeltests

Drei Anweisungen auf einer Zeile sind erlaubt; das Semikolon trennt, nicht der Zeilenumbruch. `1'bx` setzt `s` bewusst auf unbekannt. Das gibt es nur in der Simulation: Ein echter Draht ist immer 0 oder 1 (oder schwebt).

### Zeile 18: `$finish;`

Beendet die Simulation. `vvp -n` sorgt dafür, dass Icarus danach nicht in den interaktiven Modus geht. Alternative `$stop` hält nur an (für interaktives Debuggen).

## Alternativen für die ganze TB

| Idee | Vorteil | Nachteil |
| :--- | :--- | :--- |
| Ausgabe als Tabelle wie jetzt | einfach, gut zum Vorhersagen | Mensch muss vergleichen |
| Selbstprüfend: `if (z !== (s ? ~x : x)) $display("FEHLER …")` | Rechner vergleicht | Referenz muss stimmen (L04); Klammern nötig, weil `!==` stärker bindet als `? :` |
| Erschöpfend: alle 2⁵ = 32 Kombinationen von x und s | lückenlos | bei breiten Eingängen unmöglich (2³²) |
| `!==` statt `!=` im Vergleich | vergleicht auch x und z wörtlich | – |

`!==` ist der Schlüssel für selbstprüfende TBs: `4'bxxxx != 4'b0000` ergibt `x` (und ein `if` würde das als falsch werten), `4'bxxxx !== 4'b0000` ergibt sicher 1. Das kommt in L04.
