# L01c – Zeile für Zeile

Dateien: `l01c.v` (sha256 `96c05b7f…`), `tb_l01c.v` (`fd0a7225…`). Ein Umschalter `m` mit einem Flipflop `q` dahinter. Synthese-Angaben aus Yosys 0.33, `synth_xilinx -family xc7`.

Diese Erklärung nennt **keine** Ergebnisse der Simulation. Sie erklärt, was jede Zeile tut; die Werte von m und q in den 9 Zeilen sind deine Vorhersage.

~~~
a ──┐
    [MUX]── m ──[FF]── q
b ──┘  │          ▲
       s         clk
~~~

## l01c.v – das Lernmodul

~~~verilog
 1  // l01c.v - Mux (kombinatorisch) mit einem Flipflop dahinter
 2  module l01c (
 3      input  wire       clk,
 4      input  wire       s,
 5      input  wire [3:0] a,
 6      input  wire [3:0] b,
 7      output wire [3:0] m,   // sofort: s = 1 -> a, s = 0 -> b
 8      output reg  [3:0] q    // m, aber erst bei der steigenden Flanke uebernommen
 9  );
10      assign m = s ? a : b;
11      always @(posedge clk)
12          q <= m;
13  endmodule
~~~

### Zeile 3–6: Eingänge

`clk` und `s` je 1 Bit, `a` und `b` je 4 Bit. Die Reihenfolge der Ports ist frei; üblich ist Takt (und Reset) zuerst.

### Zeile 7: `output wire [3:0] m`

`m` wird mit `assign` getrieben, also `wire`. Dass `m` ein eigener Ausgang ist, ist eine Lernhilfe: So sieht man den Wert **vor** dem Flipflop. In einem echten Design wäre `m` oft nur ein internes Netz.

### Zeile 8: `output reg [3:0] q`

`q` wird im `always`-Block zugewiesen, also `reg`. Diesmal entsteht tatsächlich ein Register – aber nicht wegen `reg`, sondern wegen `@(posedge clk)` in Zeile 11.

Wichtig für die Vorhersage: `q` hat **keinen Startwert**. Bis zur ersten wirksamen Flanke ist es in der Simulation `x`. Im FPGA dagegen hat jedes Flipflop nach dem Laden des Bitstreams einen definierten Wert (das INIT-Bit, Standard 0). Simulation und Chip unterscheiden sich also am Anfang.

### Zeile 10: `assign m = s ? a : b;`

Wie `z` in L01: 4 Umschalter am selben `s`. Diesmal sind `a` und `b` unabhängige Eingänge; anders als bei `~x : x` gibt es keine XOR-Abkürzung. Für die x-Regel gilt wie in L01: Ist `s` unbekannt, ist ein Bit von `m` dort bekannt, wo `a` und `b` übereinstimmen und beide bekannt sind.

Horizont: Die Regel gilt auch umgekehrt. Ist `s` bekannt, ist der **nicht gewählte** Eingang egal, selbst wenn er `x` ist. Ein unbekanntes Signal schadet nur, wenn es tatsächlich durchgeschaltet wird.

### Zeile 11–12: das Flipflop

~~~verilog
always @(posedge clk)
    q <= m;
~~~

- Kein `begin … end`: Bei **einer** Anweisung darf es entfallen. Sobald eine zweite dazukommt, ist es Pflicht – sonst gehört die zweite Zeile nicht mehr zum `always`. Viele Stilregeln verlangen deshalb immer `begin … end`.
- `<=`: Das FF übernimmt den Wert, den `m` **unmittelbar vor** der Flanke hat.
- Steigende Flanke im Sinne von Verilog: 0 → 1, aber auch 0 → x, x → 1, 0 → z, z → 1. Geprüft mit Icarus: Ein Takt, der von `x` auf 1 geht, löst das FF aus. Deshalb setzt eine TB den Takt immer zuerst auf einen festen Wert.

Hardware laut Yosys:

| Zelle | Anzahl | Herkunft |
| :--- | :-: | :--- |
| LUT3 | 4 | `m[i] = s ? a[i] : b[i]`, drei Eingänge je Bit |
| FDRE | 4 | `q[3:0]` |
| BUFG | 1 | Taktpuffer |

Der Ausgang `m` und der D-Eingang der FFs hängen an denselben 4 LUTs. Horizont: Im Zynq-7020 hat jede Logikzelle (Slice) LUTs und FFs direkt nebeneinander; eine LUT mit FF dahinter ist das Grundmuster des ganzen FPGA. L01c ist im Kleinen genau diese Zelle.

### Alternativen zum Lernmodul

| Schreibweise | Hardware | Simulation | Einschätzung |
| :--- | :--- | :--- | :--- |
| wie oben | 4 × LUT3, 4 × FDRE | q bis zur ersten Flanke `x` | Lernform, m sichtbar |
| `always @(posedge clk) q <= s ? a : b;` | gleich | gleich | kompakt, aber m nicht mehr messbar |
| `initial q = 4'b0000;` zusätzlich | gleich, INIT = 0 | q startet bei 0 statt `x` | Vivado akzeptiert das; versteckt aber fehlende Resets |
| mit Enable: `if (en) q <= m;` | FDRE mit genutztem CE-Pin | q hält, solange `en = 0` | kostet keine LUT – das Enable ist im FF eingebaut |
| mit synchronem Reset: `if (rst) q <= 0; else q <= m;` | FDRE mit genutztem R-Pin | definierter Start nach Reset | Standard in der 7er-Serie, Thema L07 |
| `always @(*) if (en) q = m;` (ohne Takt) | **Latch** | hält bei `en = 0` | meist unbeabsichtigt, Thema L02 |

## tb_l01c.v – die Testbench

~~~verilog
 1  // tb_l01c.v - Uebung: erst den initial-Block lesen, dann vorhersagen
 2  module tb_l01c;
 3      reg        clk, s;
 4      reg  [3:0] a, b;
 5      wire [3:0] m, q;
 6      l01c dut (.clk(clk), .s(s), .a(a), .b(b), .m(m), .q(q));
 7      task show;
 8          input [79:0] was;
 9          $display("%-9s s=%b a=%b b=%b   m=%b  q=%b", was, s, a, b, m, q);
10      endtask
11      task flanke;
12          begin clk = 1'b1; #1; clk = 1'b0; #1; end
13      endtask
14      initial begin
15          clk = 1'b0;
16          a = 4'b1100;              #1; show("1 Start");
17          s = 1'b0;                 #1; show("2 s");
18          b = 4'b1010;              #1; show("3 b");
19          flanke;                       show("4 Flanke");
20          s = 1'b1;                 #1; show("5 s");
21          a = 4'b0001;              #1; show("6 a");
22          flanke;                       show("7 Flanke");
23          s = 1'bx; b = 4'b0001;    #1; show("8 s,b");
24          flanke;                       show("9 Flanke");
25          $finish;
26      end
27  endmodule
~~~

### Zeile 3–5: Deklarationen

`clk`, `s`, `a`, `b` sind `reg`, weil der `initial`-Block sie setzt. `m` und `q` sind `wire`, weil der Prüfling sie treibt – auch `q`, obwohl es im Modul ein `reg` ist. Innen `reg`, außen am Port immer ein Netz.

Merke für die Vorhersage: Alle vier `reg` sind `x`, bis ihnen etwas zugewiesen wird.

### Zeile 6: Instanz

Alle sechs Ports per Name verbunden. Die TB-Signale heißen wie die Ports; das ist Bequemlichkeit, keine Pflicht.

### Zeile 7–10: `task show`

Druckt sofort, ohne eigene Wartezeit. Gedruckt werden **alle** Eingänge, die das Ergebnis bestimmen (s, a, b), und beide Ausgänge. Das ist die Verbesserung gegenüber L01b, wo `s` fehlte. Nur `clk` wird nicht gedruckt: Es steht zum Druckzeitpunkt immer auf 0, weil jedes `flanke` mit 0 endet und vorher nie 1 gedruckt wird.

`input [79:0] was` hat Platz für 10 Zeichen; die Texte sind höchstens 8 Zeichen lang. `%-9s` druckt linksbündig auf 9 Stellen.

### Zeile 11–13: `task flanke`

| Schritt | Wirkung |
| :--- | :--- |
| `clk = 1'b1;` | steigende Flanke: das FF übernimmt das aktuelle `m` |
| `#1;` | Zeit läuft, `q` zeigt den neuen Wert |
| `clk = 1'b0;` | fallende Flanke: das FF reagiert nicht (`posedge`) |
| `#1;` | Zeit läuft |

Ein `show` direkt nach `flanke` sieht also den Zustand nach beiden Flanken. Für `q` zählt nur die steigende.

Frage zum Nachdenken, ohne Lösung hier: Würde sich an `q` etwas ändern, wenn das Modul auf `negedge clk` reagierte? Welche Zeile der TB würde dann das FF auslösen?

### Zeile 14–15: Startzustand

Vor dem ersten `show` setzt der Block **nur** `clk` (Zeile 15) und `a` (Zeile 16). Was ist zu diesem Zeitpunkt mit `s` und `b`? Und was folgt daraus nach der x-Regel für `m`? Das ist die Schlüsselfrage für Zeile 1 und 2.

### Zeile 16–24: das Muster jeder Zeile

Jede Zeile hat dieselbe Form: **ändern → warten → drucken**.

- Bei „ändern“ steht entweder eine Zuweisung an einen Eingang (`a`, `b`, `s`) oder `flanke`.
- Wird ein Eingang geändert, behalten **alle anderen** ihren bisherigen Wert. Ein `reg` in der TB vergisst nichts.
- `#1` vor `show` lässt `m` nachrechnen.
- `flanke` enthält das Warten schon selbst, deshalb steht dort kein `#1`.

Zum Mitschreiben hilft eine Spalte pro Signal; in jeder Zeile nur das ändern, was die Zeile ändert, den Rest von oben übernehmen. Dann `m` aus s, a, b berechnen und `q` nur in den Flanke-Zeilen aus dem `m` der Zeile davor übernehmen.

### Zeile 23: zwei Änderungen auf einmal

`s = 1'bx; b = 4'b0001;` – beide Zuweisungen passieren im selben Zeitpunkt, erst danach wird gewartet. Für `m` zählt nur der Endzustand nach beiden. Hier treffen x-Regel und die Frage zusammen, ob `a` und `b` sich unterscheiden.

### Zeile 25: `$finish`

Simulationsende. Die Zeit in `$finish called at …` kannst du vorher ausrechnen: jedes `#1` zählt 1, jedes `flanke` zählt 2.

## Alternativen für die TB

| Idee | Was es zeigt | Einschätzung |
| :--- | :--- | :--- |
| `clk` in `show` mitdrucken | Takt zum Druckzeitpunkt | bringt hier nichts, ist immer 0 |
| `$strobe` statt `$display` | Werte nach allen `<=` des Zeitschritts | hier gleich, weil vor dem Drucken immer `#1` steht |
| `show` direkt nach `clk = 1'b1` (vor `#1`) | Zustand im selben Zeitschritt wie die Flanke | zeigt noch das **alte** `q`, weil `<=` erst am Ende des Zeitschritts zuweist – genau der Fall, für den es `$strobe` gibt |
| VCD-Datei mit `$dumpfile("l01c.vcd"); $dumpvars(0, tb_l01c);` | Signalverlauf in GTKWave | gutes Bild für Flanken; erst nach der Vorhersage ansehen |
| Selbstprüfung `if (q !== erwartet)` | Rechner vergleicht | L04 |
