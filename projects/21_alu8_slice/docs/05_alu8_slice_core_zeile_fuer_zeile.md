# 21_alu8_slice — `alu8_slice_core.v` und `alu4_slice.v` Zeile für Zeile

Ziel dieser Datei: verstehen, **was** jede Zeile tut, **warum** sie so geschrieben ist und **warum nicht anders**. Grundlage ist der Stand HW `0x21010000`. Zeilennummern beziehen sich auf `rtl/alu4_slice.v` (kurz S) und `rtl/alu8_slice_core.v` (kurz K). Den Überblick über Hierarchie, Flags und Register gibt [02](02_verilog_deep_dive.md); hier geht es um den Code selbst.

## Grundidee in einem Satz

Die Scheibe `alu4_slice` kennt keine Opcodes, nur drei Betriebsarten (addieren, verknüpfen, rechts schieben). Der Kern `alu8_slice_core` übersetzt jeden der 16 Opcodes in wenige Steuersignale (B-Eingang, Cin, Einschub, Betriebsart) und baut aus den Ausgängen beider Scheiben die Flags. Genau diese Arbeitsteilung hatten 74181 (S-Leitungen, M) und Am2901.

## Teil 1: `alu4_slice.v`

### S1 — `` `timescale 1ns / 1ps ``

Legt nur für die Simulation fest, was `#1` bedeutet. Die Synthese ignoriert die Zeile. Sie steht trotzdem in jeder Datei, weil eine `timescale` über Dateigrenzen hinweg gilt: Eine Datei ohne eigene Angabe übernimmt die der zuvor gelesenen Datei, und das Ergebnis hinge von der Reihenfolge der Dateien ab.

### S2–S11 — Kopfkommentar

Beschreibt den Vertrag der Scheibe: drei Modi, `sr_out = a[0]` immer, `p`/`g` unabhängig vom Modus. Der Kommentar ist Teil des Entwurfs: Der Kern verlässt sich auf genau diese Eigenschaften (siehe K-Teil, Rechtsverbindung).

### S12–S26 — Ports

~~~verilog
input  wire [1:0] mode,   // 0 Addierer, 1 Logik, 2 rechts schieben
input  wire [1:0] lop,    // welche Logikfunktion
output reg  [3:0] f,      // Ergebnis
output reg        cout, c3,
output wire       p, g, z, sr_out
~~~

- **`output reg` heißt nicht Register.** `f`, `cout` und `c3` werden in einem `always @(*)` zugewiesen, darum müssen sie in Verilog-2001 als `reg` deklariert sein. Hardware ist es trotzdem reine Kombinatorik. `p`, `g`, `z`, `sr_out` kommen aus `assign`, darum `wire`.
- **Zwei Steuereingänge statt eines Opcodes.** `mode` wählt die Betriebsart, `lop` die Logikfunktion. Der 74181 trennt genauso: M wählt Arithmetik oder Logik, S3–S0 die Funktion. So bleibt die Scheibe klein und für jeden Befehlssatz verwendbar.
- **`c3` als eigener Ausgang.** Der Kern braucht für V den Übertrag *in* das oberste Bit (c7 = c3 der oberen Scheibe). Ein echter 74181 hat diesen Ausgang nicht; deshalb berechnen Schaltungen mit 74181 V oft extern aus den Vorzeichenbits.

### S27–S28 — Bit-Propagate und Bit-Generate

~~~verilog
wire [3:0] pi = a ^ b;   // Bit i reicht einen Übertrag weiter
wire [3:0] gi = a & b;   // Bit i erzeugt selbst einen Übertrag
~~~

Das sind die zwei Grundgrößen jeder Übertragslogik. `pi` mit XOR statt OR: Beide Varianten sind für die Übertragsrechnung richtig, XOR liefert aber zusätzlich das Summenbit (`s = pi ^ c`) und ist die übliche Definition für Carry-Lookahead.

### S29 — Die Summe, mit expliziten Breiten

~~~verilog
wire [4:0] sum = {1'b0, a} + {1'b0, b} + {4'd0, cin};
~~~

- **Fünf Bit** für vier Bit Operanden: Bit 4 ist der Übertrag `cout`.
- **Warum `{1'b0, a}` statt nur `a`?** Hier würde auch `a + b + cin` stimmen, weil die linke Seite 5 Bit breit ist und Verilog alle Operanden auf die Breite des Ausdrucks erweitert. Die Schreibweise macht die Breite aber sichtbar und unabhängig vom Kontext. Das ist die Lehre aus der Entwicklung: In `a + ~b` wird `b` **zuerst** auf 5 Bit erweitert und **dann** invertiert, Bit 4 von `~b` ist also 1, und der Übertrag ist in allen 512 Fällen falsch (nachgeprüft mit Icarus). Wer Breiten immer explizit schreibt, tappt nicht hinein.
- **`{4'd0, cin}`** macht aus dem 1-Bit-Cin einen 5-Bit-Wert. Nötig ist es nicht, aber es hält die Regel durch: jeder Operand hat sichtbar die Ergebnisbreite.

### S30 — Hilfssumme für c3

~~~verilog
wire [3:0] low = {1'b0, a[2:0]} + {1'b0, b[2:0]} + {3'd0, cin};
~~~

Addiert nur die unteren drei Bit; `low[3]` ist der Übertrag in Bit 3. **Warum nicht anders?** Es gäbe eine billigere Form: `c3 = sum[3] ^ a[3] ^ b[3]`, denn das Summenbit ist `a3 ^ b3 ^ c3`. Beide Formen sind gleich (für alle 512 Eingaben nachgeprüft). Die Hilfssumme sagt direkter, was gemeint ist, und die Synthese teilt die gemeinsamen Teile ohnehin. Im Gattermodell von Stufe 2 fällt c3 dann einfach als Zwischenübertrag ab.

### S32–S33 — Gruppen-Propagate und -Generate

~~~verilog
assign p = &pi;
assign g = gi[3] | (pi[3] & gi[2]) | (&pi[3:2] & gi[1]) | (&pi[3:1] & gi[0]);
~~~

- `p`: Die ganze Scheibe reicht einen Übertrag durch, wenn **jedes** Bit durchreicht (`&pi` ist das Reduktions-UND).
- `g`: Die Scheibe erzeugt selbst einen Übertrag, wenn ein Bit einen erzeugt und alle Bits darüber ihn durchreichen. Die Formel ist die ausgeschriebene Lookahead-Gleichung.
- Damit gilt `cout = g | (p & cin)`. Das prüft `tb_alu4_slice` für alle Eingaben. Genau diese Gleichung rechnet der 74182 in Stufe 3 für mehrere Scheiben gleichzeitig aus, ohne auf den Ripple zu warten.
- **Warum unabhängig vom Modus?** Der 74182 hängt außen an den Leitungen und weiß nicht, was die Scheibe gerade tut. Im Logikmodus sind `p`/`g` bedeutungslos, aber harmlos: Der Kern liest im Logikmodus keinen Übertrag.

### S34 — Null-Erkennung je Scheibe

`z = (f == 4'd0)` vergleicht das **Ergebnis**, nicht die Eingänge, und gilt in jedem Modus. Der Kern verbindet beide `z` mit UND zum Z-Flag. Das entspricht dem 74181, bei dem man die Open-Collector-Ausgänge A=B mehrerer Bausteine verdrahtet und so ein UND ohne Gatter erhält.

### S35 — `sr_out = a[0]`

Das Bit, das beim Rechtsschieben unten herausfällt, geht an die rechte Nachbarscheibe. **Wichtig:** Es hängt nur von `a` ab, nicht von `f`. Darum gibt es keine kombinatorische Schleife, obwohl zwischen den Scheiben Signale in beide Richtungen laufen: c4 von unten nach oben, `sr_out` von oben nach unten. Wäre `sr_out` aus `f` abgeleitet, könnte ein Pfad `u_lo → c4 → u_hi → f → sr_out → u_lo` entstehen, und Synthese und Simulation würden sich an der Schleife stoßen.

### S37–S58 — Der Verhaltensblock

~~~verilog
always @(*) begin
    f = 4'd0; cout = 1'b0; c3 = 1'b0;     // Vorgabewerte
    case (mode)
        2'd0: begin f = sum[3:0]; cout = sum[4]; c3 = low[3]; end
        2'd1: case (lop) 0: f = a & b; 1: f = a | b; 2: f = a ^ b; default: f = ~a; endcase
        2'd2: f = {sr_in, a[3:1]};
        default: f = 4'd0;
    endcase
end
~~~

- **`always @(*)`** nimmt automatisch alle gelesenen Signale in die Empfindlichkeitsliste. Eine Hand-Liste wie `@(a or b or mode)` vergisst leicht ein Signal; die Simulation weicht dann von der Hardware ab.
- **Blockierende Zuweisung `=`.** In kombinatorischen Blöcken ist `=` richtig: Die Zeilen werden der Reihe nach ausgewertet, spätere überschreiben frühere. `<=` gehört in getaktete Blöcke.
- **Vorgabewerte am Anfang.** Jedes Ausgangssignal bekommt zuerst einen Wert. Dadurch hat es in **jedem** Zweig einen Wert, und die Synthese erzeugt kein Latch. Ohne die Zeile `cout = 1'b0;` hätte `cout` im Logikmodus keinen Wert, Vivado würde ein Latch bauen, und der Build-Check (`Latches = 0`) bricht ab.
- **Folge für den Kern:** Im Logik- und Schiebemodus sind `cout` und `c3` garantiert 0. Darauf bauen K56–K57 (C und V) auf.
- **`default: f = ~a`** bei `lop` 3: NOT braucht nur A. `b` wird ignoriert. Mit `default` statt `2'd3` deckt der Fall auch X-Werte in der Simulation ab.
- **`2'd2: f = {sr_in, a[3:1]}`** ist das Rechtsschieben als Verkettung: oben kommt `sr_in` herein, `a[0]` fällt heraus (und geht über `sr_out` weiter). Ein Schiebeoperator `>>` würde oben immer 0 einschieben; die Verkettung lässt den Kern entscheiden, was hereinkommt.
- **`default: f = 4'd0`** für `mode` 3: wird nie benutzt, muss aber da sein, damit kein Latch entsteht und Simulation und Hardware dasselbe tun.

## Teil 2: `alu8_slice_core.v`

### K1–K9 — Kopfkommentar

Die Kurzformen `ADD B,0`, `SUB ~B,1` usw. sind die ganze Idee in einer Tabelle: Für jede Rechenoperation steht, was an den B-Eingang und was an Cin kommt. Das entspricht den S-Leitungen des 74181, mit denen er aus einem Addierer 16 arithmetische Funktionen macht.

### K10–K21 — Ports

- **`flags` als `{N, Z, C, V}`** in einem Vektor: Reihenfolge wie im FLAGS-Register und in 04, damit der AXI-Teil sie unverändert weitergeben kann.
- **`upd` als `output reg`**, weil es im selben `always`-Block wie die Dekodierung entsteht (siehe K31). Wieder kein Register.
- **`h` = C4**, der Übertrag zwischen den Scheiben. Das ist genau das Half-Carry-Flag von 8080/Z80 (H bzw. AC): Übertrag von Bit 3 nach Bit 4. Die CPUs brauchen es für `DAA`, die Korrektur von BCD-Zahlen. Hier fällt es ohne eigene Logik ab, weil die Scheibengrenze genau dort liegt.
- **`p_lo`, `g_lo`, `p_hi`, `g_hi`, `z_lo`, `z_hi`** gehen nur nach außen, ins Dashboard und später zum 74182. Für das 8-Bit-Ergebnis braucht der Kern sie nicht (außer `z_*` für Z).

### K22 — `localparam`

~~~verilog
localparam [1:0] M_ADD = 2'd0, M_LOG = 2'd1, M_SHR = 2'd2;
~~~

Namen statt Zahlen für die Betriebsarten. `localparam` statt `parameter`: Von außen soll niemand die Kodierung ändern können, sie muss zu `alu4_slice` passen. `localparam` statt `` `define ``: Ein `` `define `` gilt global für alle danach gelesenen Dateien und kann anderswo kollidieren. Die Breite `[1:0]` ist angegeben, damit der Vergleich `mode == M_SHR` (K56) zwei gleich breite Werte vergleicht. `M_ADD = 0` ist bewusst gewählt: Der Vorgabewert in K31 ist dann „Addierer“, und PASS fällt ohne eigenen Fall in diesen Modus.

### K24–K28 — Interne Signale

- `bx`, `ci`, `ins`, `vmask`, `mode` sind `reg`, weil sie im `always`-Block entstehen; Hardware ist es ein Multiplexer.
- `c4`, `c8`, `c7` heißen nach der 8-Bit-Sicht: c4 = Übertrag in Bit 4, c8 = aus Bit 7 heraus, c7 = in Bit 7 hinein. Für die obere Scheibe ist c7 deren `c3`. Die Namen machen die Flag-Formeln in K56–K57 lesbar.
- `c3_lo` wird angeschlossen, aber nirgends gelesen; die Synthese entfernt es. Er steht da, damit beide Instanzen alle Ports gleich verbinden und ein offener Port nicht wie ein Versehen aussieht.

### K30–K47 — Die Dekodierung

~~~verilog
always @(*) begin
    bx = b; ci = 1'b0; ins = 1'b0; vmask = 1'b0; mode = M_ADD; upd = 4'b1100;
    case (op)
        ...
    endcase
end
~~~

**K31, Vorgabewerte:** Wie in der Scheibe bekommt jedes Signal zuerst einen Wert, so dass kein Latch entsteht. Dazu kommt ein zweiter Nutzen: Jeder `case`-Zweig nennt nur, was **anders** ist als die Vorgabe. Die Vorgabe ist so gewählt, dass sie zu ADD (bis auf `upd`) und zu den Logik-Opcodes passt. `upd = 4'b1100` heißt „N und Z“, die Vorgabe für Logik und PASS.

Was jeder Opcode einstellt (aus K33–K45):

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

Warum gerade so:

- **SUB über ~B und Cin = 1 (K35).** A − B = A + (Zweierkomplement von B) = A + ~B + 1. `~B` ist das Einerkomplement, die fehlende 1 kommt über Cin. Es gibt keinen Subtrahierer; derselbe Addierer rechnet beides. Folge: C = 1 heißt „kein Borgen“ (6502, ARM). Bei 11 ist es umgekehrt, siehe [02](02_verilog_deep_dive.md).
- **SBC mit `ci = cin` (K36).** Mit der Konvention „C = kein Borgen“ ist ein gesetztes C genau die +1, die SUB braucht. Darum funktioniert die Kette von Byte zu Byte ohne Invertieren: erst SUB, dann SBC mit dem C des vorigen Bytes.
- **LSL als A + A (K38).** Linksschieben ist Verdoppeln. Bit 7 fällt als Übertrag c8 heraus und wird automatisch C. Kein eigener Schieber nötig, und ROL (K41) ist dasselbe mit `ci = cin`: Cin wird unten eingeschoben. Der 74181 kennt diese Funktion als „A plus A“.
- **`vmask` bei LSL und ROL.** Rechnerisch liefert A + A ein V (Vorzeichen hat sich geändert). Die Spezifikation von 04 sagt aber: LSL/ROL setzen V nicht. Darum maskiert der Kern es. Der 68000 macht es anders: Sein ASL meldet in V, ob sich das Vorzeichen geändert hat. Beides ist eine Festlegung, keine Notwendigkeit.
- **Rechtsschieben über die Rechtsverbindung (K39, K40, K42).** Ein Addierer kann nur nach links schieben (Übertrag läuft nach oben). Nach rechts braucht es eigene Leitungen. Der Kern legt nur fest, was oben in die obere Scheibe hineinkommt: 0 (LSR), A7 (ASR, Vorzeichen bleibt), cin (ROR). ROR ist damit ein Rotieren **durch** das Carry, wie bei 6502.
- **INC über B = 00, Cin = 1 (K43)** und **DEC über B = FF, Cin = 0 (K44).** FF ist −1 im Zweierkomplement, also A + FF = A − 1. Hier ist **nicht** ~B im Spiel. Bei DEC ist C nur bei A = 00 gleich 0 (dort wird geborgt), V nur bei A = 80. Bei INC ist V genau bei A = 7F gesetzt, C bei A = FF.
- **Logik mit `lop = op[1:0]` (K37, K49).** Die Opcodes 4–7 sind in 04 so verteilt, dass die unteren zwei Bits direkt AND, OR, XOR, NOT wählen. Deshalb braucht der Kern für alle vier nur einen Fall. Eine Opcode-Tabelle, die auf billiges Dekodieren achtet, spart Logik; echte CPUs sind voll solcher Zuordnungen.
- **PASS als `default` (K45).** A + 0 + 0 liefert A, Z und N stimmen von selbst, C und V sind 0. Es ist der einzige Fall ohne eigene Zeile. `default` statt `4'hF` deckt zusätzlich X-Werte in der Simulation ab.
- **`case` statt `if … else if`.** Alle Fälle schließen sich aus; `case` drückt einen Multiplexer ohne Rangfolge aus. Eine `if`-Kette würde eine Priorität beschreiben, die es nicht gibt, und liest sich bei 16 Fällen schlechter.
- **`4'h4, 4'h5, 4'h6, 4'h7:`** fasst mehrere Werte in einem Zweig zusammen, kürzer als vier gleiche Zeilen.

### K49–K54 — Die zwei Instanzen

~~~verilog
alu4_slice u_lo (.a(a[3:0]), .b(bx[3:0]), .cin(ci), .mode(mode), .lop(op[1:0]),
                 .sr_in(so_hi), .f(f_lo), .cout(c4), ...);
alu4_slice u_hi (.a(a[7:4]), .b(bx[7:4]), .cin(c4), .mode(mode), .lop(op[1:0]),
                 .sr_in(ins), .f(f_hi), .cout(c8), .c3(c7), ...);
~~~

- **Benannte Anschlüsse `.a(...)`** statt Reihenfolge: Bei 13 Ports wäre eine Verwechslung in der Reihenfolge kaum zu sehen und würde trotzdem übersetzen. Mit Namen meldet das Werkzeug einen Tippfehler.
- **Die Übertragskette:** `u_lo.cout` → `c4` → `u_hi.cin`. Das ist der Ripple zwischen den Scheiben, genau wie zwei 74181 ohne 74182. In Stufe 3 tritt an diese Stelle der Lookahead: c4 wird dann aus `g_lo | (p_lo & ci)` berechnet statt abgewartet.
- **Die Schiebekette läuft andersherum:** `u_hi.sr_out` → `so_hi` → `u_lo.sr_in`. Oben kommt `ins` hinein (K39–K42), unten fällt `so_lo` = A0 heraus und wird C. Keine Schleife, siehe S35.
- **`mode` und `lop` gehen an beide Scheiben gleich.** Beide tun immer dasselbe; nur Daten und Ketten unterscheiden sich. So ist es auch bei echten Bit-Slice-Bausteinen: Steuerleitungen parallel, Daten und Überträge in Reihe.
- **Warum zwei Instanzen und keine `generate`-Schleife?** Bei zwei Scheiben ist die Schleife länger als der ausgeschriebene Code, und die beiden Enden sind ohnehin Sonderfälle (unten `ci`, oben `ins`, nur oben c7/c8 für die Flags). Bei 16 oder 32 Bit wäre `generate for` mit einem Übertragsvektor die richtige Form.

### K56–K57 — C und V

~~~verilog
wire c_flag = (mode == M_SHR) ? so_lo : c8;   // M_LOG: c8 = 0
wire v_flag = (c7 ^ c8) & ~vmask;             // ausserhalb M_ADD: c7 = c8 = 0
~~~

- **C hat zwei Quellen:** beim Rechtsschieben das herausgefallene Bit A0, sonst den Übertrag aus Bit 7. Bei LSL/ROL ist c8 bereits das herausgeschobene A7, darum braucht Linksschieben keinen eigenen Fall.
- **Logik braucht keinen Fall:** Die Scheibe setzt `cout` im Logikmodus auf 0 (Vorgabe in S39), also ist C = 0. Der Kommentar hält diese Abhängigkeit fest. Ändert jemand die Vorgabe in der Scheibe, merkt es die Testbench.
- **V = c7 ⊕ c8:** Ein Überlauf mit Vorzeichen liegt genau dann vor, wenn der Übertrag in das Vorzeichenbit und der aus ihm heraus verschieden sind. Beispiel 7F + 01: in Bit 7 geht ein Übertrag hinein (c7 = 1), keiner heraus (c8 = 0), Ergebnis 80 = −128, V = 1. Die gleichwertige Form „beide Operanden gleiches Vorzeichen, Ergebnis anderes“ bräuchte bei SUB das invertierte B; die Übertragsform gilt für jede Rechnung über den Addierer ohne Sonderfall.
- **Außerhalb des Addierers** sind c7 und c8 laut S38–S40 gleich 0, also V = 0. `vmask` schaltet V nur bei LSL/ROL ab.
- **`wire` mit Zuweisung in der Deklaration** ist eine Kurzform für `wire c_flag; assign c_flag = ...;`.

### K59–K61 — Ausgänge

~~~verilog
assign r     = {f_hi, f_lo};
assign h     = c4;
assign flags = {f_hi[3], z_hi & z_lo, c_flag, v_flag};
~~~

- `r` setzt das Byte aus den zwei Halbbytes zusammen; die Verkettung `{}` legt fest, welches oben liegt.
- **N = `f_hi[3]`**, das oberste Ergebnisbit. Im Zweierkomplement ist das das Vorzeichen.
- **Z = `z_hi & z_lo`**: Das Byte ist null, wenn beide Hälften null sind. Ein Vergleich `r == 0` wäre gleichwertig. Die Scheibenform zeigt aber, wie es mit Bausteinen geht, und liefert Z je Scheibe fürs Dashboard.
- **Kein Flag kommt aus einem eigenen Rechenwerk.** Alles fällt aus dem Addierer oder der Schiebekette ab. Das ist der Grund, warum der Kern kleiner ist als die flache Referenz, die C als Vergleich und V als Bereichsprüfung rechnet (Messung in [02](02_verilog_deep_dive.md)).

## Warum nicht anders: Alternativen im Überblick

| Alternative | Was sie ändern würde | Warum nicht hier |
| :--- | :--- | :--- |
| Ein `case` mit `r = a + b`, `r = a - b`, … (flach) | kürzer | gibt es als `alu8_ref`; zeigt keine Scheiben, kein c4/c7, keine P/G für Stufe 3. Größer (87 statt 60 LUT in Vivado). |
| `assign {c8, r} = a + bx + ci;` ohne Scheiben | nur ein Addierer | c4, c7, P/G/Z je Scheibe fehlen; Stufe 2 und 3 hätten keine Schnittstelle. |
| Opcode direkt in die Scheibe | Scheibe dekodiert selbst | Scheibe wäre an diesen Befehlssatz gebunden; der 74181 trennt bewusst Funktion (S, M) von Befehl. |
| `>>` und `<<` statt Rechtsverbindung und A + A | geläufiger | `>>` füllt immer mit 0, der Kern will 0, A7 oder cin einschieben; Linksschieben über den Addierer liefert C ohne Zusatzlogik. |
| SystemVerilog (`always_comb`, `enum`, `unique case`) | bessere Prüfungen beim Übersetzen | Projektstandard ist Verilog-2001 für Icarus, Yosys und netlistsvg; 04 und 11 sind auch Verilog-2001. |
| Sensitivitätsliste von Hand | – | Fehleranfällig; `@(*)` ist seit Verilog-2001 die sichere Form. |
| Ohne Vorgabewerte, jeder Zweig vollständig | gleiche Hardware | 13 Zweige × 6 Signale; ein vergessenes Signal erzeugt ein Latch. |

## Was man an diesem Beispiel über Verilog lernt

1. `reg` ist ein Sprachtyp, kein Flipflop. Ob ein Register entsteht, entscheidet allein ein getakteter Block.
2. Kombinatorik: `always @(*)`, blockierend `=`, Vorgabewerte zuerst, jeder `case` mit `default`. Dann entsteht kein Latch.
3. Breiten immer sichtbar machen (`{1'b0, a}`), besonders bei `~` und `-`. Verilog erweitert vor der Operation auf die Breite des ganzen Ausdrucks.
4. Mit Steuersignalen arbeiten statt mit Opcodes: Ein Modul, das „was“ macht (Scheibe), und eines, das „wann“ entscheidet (Kern). Das hält beide klein und testbar.
5. Kombinatorische Schleifen vermeiden, auch wenn Signale in beide Richtungen laufen: Ausgänge nach rechts nur aus Eingängen ableiten (`sr_out = a[0]`).
6. Flags aus vorhandenen Signalen ablesen (c7, c8, A0) statt sie getrennt zu berechnen. Das spart Logik und macht Sonderfälle seltener.
7. Jede Behauptung hier ist durch eine erschöpfende Testbench gedeckt (`tb_alu4_slice`, `tb_alu8_slice`): Bei 8 Bit kann man alle Eingaben durchprobieren, statt nachzudenken, ob ein Fall fehlt.
