# L01b – Zeile für Zeile

Dateien: `l01b.v` (sha256 `2e7809e9…`), `tb_l01b.v` (`45d4f355…`). Vier Module, die alle `z = s ? ~x : x` beschreiben, und eine TB, die sie nebeneinander laufen lässt. Synthese-Angaben aus Yosys 0.33, `synth_xilinx -family xc7`.

Die drei offenen Prüffragen zu L01b werden hier bewusst **nicht** beantwortet. Die Abschnitte dazu folgen, wenn du sie beantwortet hast.

## l01b.v – vier Schreibweisen

~~~verilog
 1  // l01b.v - gleiche Aufgabe, vier Schreibweisen: z = s ? ~x : x
 2  // A: zwei assign, absichtlich "falsch herum" (z zuerst)
 3  module var_a (input wire [3:0] x, input wire s, output wire [3:0] z);
 4      wire [3:0] y;
 5      assign z = s ? y : x;
 6      assign y = ~x;
 7  endmodule
~~~

### Mehrere Module in einer Datei

Eine Datei darf beliebig viele Module enthalten. Icarus übersetzt alle und sucht sich als Top die Module, die niemand instanziiert (hier nur `tb_l01b`). Vivado erwartet meist ein Modul pro Datei mit gleichem Namen – Konvention, keine Pflicht.

### Zeile 3: Portliste in einer Zeile

Dieselbe ANSI-Portliste wie in L01, nur kompakt. Für kleine Module üblich, ab drei, vier Ports lesbarer untereinander.

### Zeile 4: `wire [3:0] y;` – internes Netz

Ein Signal, das nur innerhalb des Moduls existiert. Von außen unsichtbar; in der TB ist es trotzdem erreichbar über einen **hierarchischen Namen**: `a.y` (Instanz `a`, Signal `y`). Das ist ein Simulations-Werkzeug, synthetisierbar ist es nicht.

### Zeile 5–6: zwei `assign` in „falscher“ Reihenfolge

`z` liest `y`, bevor `y` im Text definiert ist. Das ist egal (in der TB lässt sich `y` übrigens als `a.y` mitlesen – geprüft): Beide Verbindungen bestehen gleichzeitig, wie zwei Drähte in einem Schaltplan. Der Simulator rechnet nach, sobald sich `x` ändert: erst `y` (weil es von `x` abhängt), dann `z` (weil es von `y` abhängt) – alles in null Zeit.

Hardware: 4 × LUT2, je Bit `z[i] = x[i] ^ s`. Das interne `y` verschwindet in den LUTs.

~~~verilog
 8  // B: always @(*), richtige Reihenfolge (y zuerst)
 9  module var_b (input wire [3:0] x, input wire s, output reg [3:0] z);
10      reg [3:0] y;
11      always @(*) begin
12          y = ~x;
13          z = s ? y : x;
14      end
15  endmodule
~~~

### Zeile 9: `output reg [3:0] z`

`z` wird jetzt in einem `always`-Block zugewiesen, deshalb `reg`. Hardware ist trotzdem **kein Register**, sondern dieselbe Logik wie in A.

### Zeile 10: `reg [3:0] y;`

Aus demselben Grund `reg`: `y` wird im `always` zugewiesen.

### Zeile 11: `always @(*)`

- `always` = läuft immer wieder, eine Endlosschleife.
- `@(*)` = **Ereignissteuerung**: warte, bis sich irgendein Signal ändert, das der Block liest. Der Stern bildet diese Liste (Sensitivitätsliste) automatisch.

Die ältere Schreibweise mit Liste von Hand: `always @(x or s)`. Vergisst man darin ein Signal, rechnet die Simulation bei dessen Änderung nicht nach, die Synthese ignoriert die Liste aber – ein Mismatch. Deshalb immer `@(*)`.

### Zeile 12–13: blockierende Zuweisung `=`

`=` wirkt sofort: Zeile 13 sieht schon das neue `y` aus Zeile 12. Der Block ist ein „Rechenzettel“, der von oben nach unten durchgerechnet wird.

Hardware: wie A, 4 × LUT2.

~~~verilog
16  // C: always @(*), vertauscht (z zuerst)
17  module var_c (input wire [3:0] x, input wire s, output reg [3:0] z);
18      reg [3:0] y;
19      always @(*) begin
20          z = s ? y : x;
21          y = ~x;
22      end
23  endmodule
~~~

### Zeile 20–21: die Falle

Zeile 20 liest `y`, **bevor** Zeile 21 es neu berechnet. `z` bekommt also das `y` vom letzten Durchlauf.

Warum rechnet der Simulator nicht einfach nach, sobald `y` sich in Zeile 21 ändert? `y` steht doch in der Sensitivitätsliste, weil der Block es liest. Der Grund ist subtil: Während der Block läuft, **wartet er nicht** an `@(*)`. Die Änderung von `y` passiert mitten im Durchlauf; wenn der Block danach wieder bei `@(*)` ankommt, ist das Ereignis schon vorbei. Ein Ereignis, auf das gerade niemand wartet, geht verloren.

Die Synthese sieht dagegen nur die Logik: `y` ist `~x`, `z` hängt von `s`, `y`, `x` ab. Sie baut wieder 4 × LUT2 und meldet **kein Latch** (Yosys: `No latch inferred`), also auch keine Warnung. Ergebnis: **Simulation/Synthese-Mismatch**.

Wer findet so etwas? Ein **Linter** wie Verilator (`verilator --lint-only -Wall`) prüft kombinatorische Blöcke auf solche Muster; in SystemVerilog gibt es außerdem `always_comb`, das Werkzeugen strengere Prüfungen erlaubt. Welche Meldung genau erscheint, hängt von Werkzeug und Version ab – das probieren wir aus, wenn Verilator installiert ist. Icarus und Yosys schweigen hier beide.

~~~verilog
24  // D: getaktet - y und z sind Flipflops, Wechsel nur bei steigender Flanke
25  module var_d (input wire clk, input wire [3:0] x, input wire s, output reg [3:0] z);
26      reg [3:0] y;
27      always @(posedge clk) begin
28          y <= ~x;
29          z <= s ? y : x;
30      end
31  endmodule
~~~

### Zeile 25: zusätzlicher Port `clk`

Getaktete Logik braucht einen Takt. Yosys legt einen `BUFG` dazwischen: das ist der globale Taktpuffer, der den Takt mit geringem Versatz (Skew) an alle Flipflops verteilt. Im echten Design kommt der Takt aus einem Taktpin oder einem PLL/MMCM.

### Zeile 27: `always @(posedge clk)`

Der Block wartet auf eine **steigende Flanke** von `clk`. Als steigend gelten 0 → 1, aber auch 0 → x, x → 1, 0 → z und z → 1. Das wird in L01c wichtig, wenn ein Takt nicht initialisiert ist. `negedge` wäre die fallende Flanke.

### Zeile 28–29: nicht blockierende Zuweisung `<=`

`<=` liest zuerst alle rechten Seiten mit den Werten **vor** der Flanke und weist erst am Ende des Zeitschritts zu („Foto“). Zeile 29 sieht deshalb noch das alte `y`.

Hardware, laut Yosys:

| Zelle | Anzahl | Herkunft |
| :--- | :-: | :--- |
| FDRE | 8 | 4 FFs für `y`, 4 für `z` |
| INV | 4 | `~x` vor dem `y`-FF |
| LUT3 | 4 | `z`-Eingang: `s ? y : x`, drei Eingänge je Bit |
| BUFG | 1 | Taktpuffer |

`FDRE` ist das Standard-Flipflop der 7er-Serie: **D**-FF mit **R**eset (synchron) und **E**nable. Reset und Enable sind hier fest inaktiv, weil der Code keine verlangt. In L07 kommt `FDCE` (asynchroner Reset) dazu.

Horizont – ein Detail, das leicht übersehen wird: Im `z`-Zweig steht `x`, also der **aktuelle** Eingang, nicht ein gespeicherter. Bei `s = 0` geht `x` durch eine FF-Stufe, bei `s = 1` durch zwei (`x` → `y` → `z`). Die Latenz hängt hier also vom Steuersignal ab. In der TB ist immer `s = 1`, deshalb sieht man das nicht. In echten Designs ist so etwas meist ein Fehler, weil zwei Datenpfade unterschiedlich alt zusammenkommen.

## tb_l01b.v – die Testbench

~~~verilog
 1  // tb_l01b.v - legt x an, gibt Takt-Flanken, vergleicht A/B/C/D
 2  module tb_l01b;
 3      reg        clk, s;
 4      reg  [3:0] x;
 5      wire [3:0] za, zb, zc, zd;
 6      var_a a (.x(x), .s(s), .z(za));
 7      var_b b (.x(x), .s(s), .z(zb));
 8      var_c c (.x(x), .s(s), .z(zc));
 9      var_d d (.clk(clk), .x(x), .s(s), .z(zd));
10      task show;
11          input [79:0] was;
12          $display("%-10s x=%b  A=%b  B=%b  C=%b  D=%b", was, x, za, zb, zc, zd);
13      endtask
14      task flanke;   // eine steigende Taktflanke
15          begin clk = 1'b1; #1; clk = 1'b0; #1; end
16      endtask
17      initial begin
18          clk = 1'b0; s = 1'b1;
19          x = 4'b0101; #1; show("x neu");
20          flanke;          show("Flanke 1");
21          flanke;          show("Flanke 2");
22          x = 4'b1001; #1; show("x neu");
23          flanke;          show("Flanke 3");
24          flanke;          show("Flanke 4");
25          $finish;
26      end
27  endmodule
~~~

### Zeile 3: `reg clk, s;`

Zwei 1-Bit-Variablen in einer Zeile. Beide sind bis Zeile 18 `x`.

### Zeile 5: vier Messleitungen

Jede Variante bekommt ihren eigenen Ausgang. So laufen alle vier **parallel am selben Eingang** – ein direkter Vergleich in einer Simulation.

### Zeile 6–9: vier Instanzen

Die Instanznamen `a`, `b`, `c`, `d` sind frei gewählt. Instanzen und Signale teilen sich **einen** Namensraum im Modul: Ein Signal `a` neben der Instanz `a` ergibt den Fehler `'a' has already been declared in this scope` (geprüft mit Icarus). Üblich sind deshalb Präfixe wie `u_a` oder `dut_a`.

### Zeile 10–13: `task show`

Ein **Task** ist ein Unterprogramm der TB. Aufrufen wirkt so, als stünde sein Inhalt an der Aufrufstelle.

- Zeile 11 `input [79:0] was;` – ein Argument mit 80 Bit, also Platz für 10 Zeichen zu je 8 Bit (ASCII). Ein String in Verilog ist einfach ein Bitvektor.
- Kürzere Texte werden **links mit Null-Bytes** aufgefüllt. Icarus lässt führende Nullen bei `%s` weg; andere Simulatoren drucken sie teils als Leerzeichen.
- Zeile 12 `%-10s` – Text linksbündig auf 10 Stellen.
- Der Task enthält kein `#`: Er druckt sofort.

Die ältere Schreibweise (Verilog-1995, hier verwendet) mit `input` im Rumpf. Moderne Alternative:

~~~verilog
task show(input [79:0] was);
    $display(...);
endtask
~~~

### Zeile 14–16: `task flanke`

Ein ganzer Takt: `clk` auf 1 (steigende Flanke, D schaltet), `#1` warten, `clk` auf 0 (fallende Flanke, D reagiert nicht), `#1` warten. Wer danach `show` aufruft, sieht den Zustand nach beiden Flanken.

Alternative, wie man Takte meist erzeugt: ein freilaufender Taktgenerator.

~~~verilog
initial clk = 1'b0;
always #5 clk = ~clk;      // Periode 10 Zeiteinheiten
...
@(posedge clk);            // im initial-Block: auf die nächste Flanke warten
~~~

Vorteil: realistischer, Takt läuft unabhängig vom Stimulus. Nachteil: Man muss genau überlegen, **wann** man Eingänge ändert (am besten bei der fallenden Flanke), sonst ändern sich Daten und Takt im selben Zeitschritt – ein Wettlauf (Race) in der Simulation. Die `flanke`-Methode vermeidet das, weil alles strikt nacheinander passiert.

### Zeile 18: Startwerte

`clk = 1'b0; s = 1'b1;` – genau diese Zeile wurde in der Vorhersage übersehen. Merke: Die TB **vor** dem ersten `show` vollständig lesen.

### Zeile 19–24: Ablauf

Jede Zeile: Eingang ändern oder Takt geben, dann drucken. Die Zeit läuft je `#1` bzw. je `flanke` um 2 weiter; `$finish called at 10`.

Schwäche dieser TB (in GRUNDLAGEN vermerkt): `s` wird nicht gedruckt. Verbesserung: `s=%b` in Zeile 12 aufnehmen.

## Alternativen im Überblick

| Variante | Hardware (Yosys) | Simulation | Bewertung |
| :--- | :--- | :--- | :--- |
| A: `assign` | 4 × LUT2 | sofort richtig, Reihenfolge egal | erste Wahl für einfache Logik |
| B: `always @(*)` mit `=`, richtige Reihenfolge | 4 × LUT2 | sofort richtig | gut für `case`/`if` (L02) |
| C: `always @(*)`, vertauscht | 4 × LUT2 | hinkt eine Änderung nach | Fehler; Linter findet ihn |
| D: `always @(posedge clk)` mit `<=` | 8 × FDRE, 4 × INV, 4 × LUT3 | ändert sich nur bei Flanken | Pipeline; Latenz abhängig von `s` |
| E: `always @(posedge clk) z <= s ? ~x : x;` | 4 × FDRE, 4 × LUT2 | eine Flanke Latenz | wenn man nur ein FF pro Bit will |
