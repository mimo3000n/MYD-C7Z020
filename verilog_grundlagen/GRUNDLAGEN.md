# Verilog-Grundlagen – Lektionen und Lernstand

Begleitdokument zum Grundlagen-Chat. Ziel: Verilog von Grund auf verstehen, damit die Grundbaustein-Projekte 22–29 (Mux bis Zustandsautomat) mit eigenen Vorhersagen und selbst geschriebenem Lernkern gelingen. Die Lektionen liegen in WSL unter `~/FPGA/verilog_grundlagen/lNN_name/`; eine Kopie steht im Repo MYD-C7Z020 unter `verilog_grundlagen/` (Push nur auf ausdrückliche Anweisung, ohne `*.vvp`).

Stand: 2026-12-09

## Ablauf jeder Lektion

1. **Grundlagenteil:** das nötige Stück Verilog an einem Mini-Beispiel (5–15 Zeilen).
2. **TB lesen:** Startwerte im `initial`-Block, dann Zeile für Zeile, was sich ändert.
3. **Vorhersage:** Tabelle der Ausgabe ausfüllen, mit Begründung. Fragezeichen sind erlaubt.
4. **Simulation:** `iverilog -o lNN.vvp lNN.v tb_lNN.v && vvp -n lNN.vvp`
5. **Vergleich:** jede Abweichung gründlich erklären – dort steckt der Lernstoff.
6. **Abschlussfragen:** 2–3 Fragen ohne Nachschlagen, eine greift vor. Lücken werden vertieft.

## Lektionsplan

| Lektion | Inhalt | Bezug zu 22_mux | Stand |
| :- | :--- | :--- | :--- |
| L01 | Vektor `[3:0]`, `~`, `? :`, vierwertige Logik (0/1/x/z) | mux2, X-Verhalten | abgeschlossen |
| L01b | `assign` / `always @(*)` / `always @(posedge clk)`, `=` gegen `<=` | Lesen des Gerüsts | Vorhersage verglichen, 3 Prüffragen offen |
| L01c | TB lesen: Startwerte, Halten eines FF, x-Regel | Testbenches von 22 | Original wiederhergestellt (09.12.), Vorhersage offen |
| L02 | `always @(*)`, `wire`/`reg` (reg ist kein Register), `case`, Latch | mux4 mit case, Latch-Übung | offen |
| L03 | Bitauswahl `d[sel]`, `{a,b}`, `{4{a}}`, Kontextbreite (`a + ~b`) | mux4 mit Index, UND-ODER | offen |
| L04 | TB: `initial`, `#`, `for`, `$display`, check-Task, Summary, erschöpfend | TB von 22 | offen |
| L05 | Hierarchie: Instanzen, Ports per Name, `parameter` | Gatterform aus g_and2 … | offen |
| L06 | Präprozessor: `` `ifdef ``, `` `define ``, `-D`, `` `include `` | Gegenproben, Latch-Übung | offen |
| L07 | getaktet vertieft: Reset sync/async (FDRE/FDCE), Pipeline | Gerüst, 27–29 | offen |

Für 22 Schritt 1 (Kern selbst schreiben) nötig: L01–L06. P0.3 (Yosys-Zellen der Vorlage) erst nach L03.

## L01 – Vektor, Inverter, Auswahl

Dateien: `l01_vektor_inv_mux/l01.v` (sha256 `b2457a78…`), `tb_l01.v` (`2496f139…`).

~~~verilog
assign y = ~x;                      // 4 Inverter
assign z = s ? y : x;               // 4 Umschalter am selben s
assign w = s ? 4'b1010 : 4'b1000;   // zwei feste Muster
~~~

### Vorhersage gegen Simulation

| Zeile | s | x | y (Vorh.) | z (Vorh.) | w (Vorh.) | w (Simulation) | |
| :-: | :-: | :-: | :-: | :-: | :-: | :-: | :-: |
| 1 | 0 | 0000 | 1111 | 0000 | 1000 | 1000 | ✓ |
| 2 | 0 | 0001 | 1110 | 0001 | 1000 | 1000 | ✓ |
| 3 | 0 | 0010 | 1101 | 0010 | 1000 | 1000 | ✓ |
| 4 | 0 | 0011 | 1100 | 0011 | 1000 | 1000 | ✓ |
| 5 | 1 | 0011 | 1100 | 1100 | 1010 | 1010 | ✓ |
| 6 | x | 0011 | 1100 | xxxx | **1000** | **10x0** | ✗ |

y und z waren in allen Zeilen richtig.

### Erklärung der Abweichung (Zeile 6)

Bei `s = x` wählt der Simulator keinen Zweig. Er berechnet beide und vergleicht Bit für Bit:

~~~
s = 1 -> 1010
s = 0 -> 1000
Bit 3:   1 = 1  -> 1   (sicher)
Bit 2:   0 = 0  -> 0   (sicher)
Bit 1:   1 # 0  -> x   (haengt von s ab)
Bit 0:   0 = 0  -> 0   (sicher)
        => 10x0
~~~

z: y = 1100 und x = 0011 unterscheiden sich in allen Bits → `xxxx`. Regel: **unbekannt nur dort, wo das Ergebnis wirklich von s abhängt.**

Die Vorhersage `1000` entspricht der Semantik von `if`: `if (s)` behandelt x wie „falsch“ und nimmt den else-Zweig. `? :` liefert `10x0`. Gleiche Hardware, anderes Simulationsverhalten: `if` ist **X-optimistisch** (kann Fehler verstecken), `? :` ist genauer.

### Abschlussfragen

| Frage | Antwort | Bewertung |
| :--- | :--- | :--- |
| Inverter bei `x[3:0]` und `x[15:0]`? | 4 und 16 | ✓ |
| `s = x`, a = b = 1111: `s ? a : b`? Warum physikalisch richtig? | 1111, Begründung offen | Wert ✓. Begründung: beide Eingänge gleich → die Stellung des Umschalters ist egal |
| Kann ein echter Mux mit d0 = d1 = 1 beim Wechsel von sel kurz 0 zeigen? | ja, durch unterschiedliche Gatterlaufzeiten | ✓, vertieft unten |
| Prüffrage: s = x, a = 1100, b = 1110 | 11x1 | richtig 11x0 – Bit 0 verlesen, Prinzip sitzt |

### Vertiefung: statischer 1-Hazard

~~~
y = (d0 AND /sel) OR (d1 AND sel)      mit d0 = d1 = 1

sel --------+---------------[AND]-- T1 = sel  --+
            |                                   [OR]-- y
            +--[INV]-- /sel -[AND]-- T2 = /sel --+

sel 1 -> 0:
sel   ~~~~~~~~\________________
/sel  ________________/~~~~~~~~   (um die Inverterlaufzeit spaeter)
y     ~~~~~~~~~~\____/~~~~~~~~   kurz 0: T1 schon 0, T2 noch nicht 1
~~~

- Nur bei sel 1 → 0. Bei 0 → 1 sind T1 und T2 kurz beide 1, y bleibt 1.
- Konsensterm `d0 AND d1` hält das OR beim Umschalten auf 1 (logisch überflüssig, elektrisch nötig).
- Die Simulation zeigt das nur mit `#`-Laufzeiten. In 22 wird es mit dem DSLogic gemessen; offen bleibt dort, ob ein Mux in **einer** LUT auch glitcht (P-Frage in 22).

## L01b – parallel oder nacheinander

Dateien: `l01b_parallel_sequentiell/l01b.v` (`2e7809e9…`), `tb_l01b.v` (`45d4f355…`). Vier Varianten von z = s ? ~x : x, in der TB immer mit **s = 1** (erste Zeile des `initial`-Blocks):

| Variante | Schreibweise | Art |
| :- | :--- | :--- |
| A | zwei `assign`, z zuerst geschrieben | kombinatorisch |
| B | `always @(*)`, erst `y = ~x;` dann `z = …` | kombinatorisch |
| C | `always @(*)`, vertauscht: erst `z = …` dann `y = ~x;` | kombinatorisch, Falle |
| D | `always @(posedge clk)`: `y <= ~x; z <= s ? y : x;` | getaktet, 2 FF |

### Vorhersage gegen Simulation

Vorhersage:

| Zeile | x | A | B | C | D |
| :--- | :-: | :-: | :-: | :-: | :-: |
| x neu | 0101 | xxxx | xxxx | xxxx | xxxx |
| Flanke 1 | 0101 | xxxx | xxxx | xxxx | 1010 |
| Flanke 2 | 0101 | xxxx | xxxx | xxxx | 1010 |
| x neu | 1001 | xxxx | xxxx | xxxx | xxxx |
| Flanke 3 | 1001 | xxxx | xxxx | xxxx | 0110 |
| Flanke 4 | 1001 | xxxx | xxxx | xxxx | 0110 |

Simulation:

~~~
x neu      x=0101  A=1010  B=1010  C=xxxx  D=xxxx
Flanke 1   x=0101  A=1010  B=1010  C=xxxx  D=xxxx
Flanke 2   x=0101  A=1010  B=1010  C=xxxx  D=1010
x neu      x=1001  A=0110  B=0110  C=1010  D=1010
Flanke 3   x=1001  A=0110  B=0110  C=1010  D=1010
Flanke 4   x=1001  A=0110  B=0110  C=1010  D=0110
~~~

Treffer: C in den ersten drei Zeilen, D in „x neu (0101)“, „Flanke 2“ und „Flanke 4“.

### Erklärung der Abweichungen

**A und B:** Ursache war die Annahme, s sei unbestimmt – `s = 1'b1` im `initial`-Block wurde übersehen. Unter dieser Annahme war die Rechnung richtig (~x und x unterscheiden sich in jedem Bit → `xxxx`). Tatsächlich rechnen A und B als reine Logik **sofort und ohne Takt**: z = ~x, also 1010 bzw. 0110. Der Takt geht nur an D.

**C:** Die xxxx am Anfang stimmen (y wird gelesen, bevor es je berechnet wurde). Bei „x neu (1001)“ läuft der Block wieder los, die erste Zeile liest das **alte** y = 1010, erst danach wird y = 0110. C hinkt eine Eingangsänderung nach; Taktflanken ändern nichts. Die Synthese baut trotzdem die richtige Schaltung → **Simulation/Synthese-Mismatch**.

**D:** zwei Punkte.

~~~
             y vor   z liest y     nach der Flanke
             Flanke  vor Flanke    y        z
Flanke 1     xxxx    xxxx      ->  1010     xxxx   <- z bekommt das ALTE y
Flanke 2     1010    1010      ->  1010     1010
(x wird 1001)
Flanke 3     1010    1010      ->  0110     1010
Flanke 4     0110    0110      ->  0110     0110
~~~

1. **Zwei Flanken, nicht eine:** Pipeline x → [FF y] → [FF z]; jede Stufe kostet einen Takt. Echte Hardware, Simulation und Chip stimmen überein.
2. **Halten:** Ändert sich x zwischen zwei Flanken, merkt ein FF nichts. D bleibt bei „x neu (1001)“ auf 1010, nicht `xxxx`.

| Variante | Reagiert auf | Verzögerung |
| :- | :--- | :--- |
| A, B | jede Eingangsänderung, sofort | keine (im Chip: ns Laufzeit) |
| C | Eingangsänderung, liest altes y | nur in der Simulation, im Chip keine |
| D | nur Taktflanken | 2 Takte |

Lehren: Beim Lesen einer TB zuerst die Startwerte im `initial`-Block ansehen; alles, was dort nicht gesetzt wird, ist `x`. Eine gute TB druckt alle Eingänge, die das Ergebnis bestimmen – die TB von L01b druckt s nicht (Schwäche der TB, in 22 vermeiden).

**Offene Prüffragen:** (1) Ändert sich B ohne Taktflanken? (2) Wie viele Flanken bis z bei drei FFs in Reihe (x → a → b → z)? (3) Was ändert sich in D, wenn die zwei `<=`-Zeilen vertauscht werden?

## L01c – Testbench lesen

Dateien: `l01c_tb_lesen/l01c.v` (`96c05b7f…`), `tb_l01c.v` (`fd0a7225…`). Schaltung: `m = s ? a : b` (kombinatorisch), `q <= m` bei steigender Flanke. Die TB setzt s und b absichtlich erst später. Vorhersage offen (Tabelle mit s, a, b, m, q für 9 Zeilen).

Leseschema: (1) Startzustand – was setzt der `initial`-Block vor der ersten `show`? Alles andere ist `x`. (2) Zeile für Zeile mitschreiben, was sich ändert; ein TB-`reg` hält seinen Wert. (3) m folgt sofort; q ändert sich nur bei „Flanke“ und übernimmt das m von vor der Flanke. (4) x-Regel aus L01.

TB-Mechanik: `task show` druckt sofort, das Warten (`#1`) steht im `initial`-Block vor jedem `show`. `task flanke` ist ein ganzer Takt: clk = 1, `#1`, clk = 0, `#1`. Ein `show` nach `flanke` sieht also den Zustand nach steigender und fallender Flanke.

## Dateien, Prüfsummen, Wiederherstellung

Am 09.12.2026 fehlten `l01b_parallel_sequentiell/` und `l01c_tb_lesen/`, obwohl beide Blöcke als geliefert galten. Beide wurden aus den Original-Blöcken bitgenau wiederhergestellt (sha256 wie oben). Original-Blöcke, volle Prüfsummen, Prüfblock und Checkliste für neue Lektionen stehen im Claude-Dokument [Verilog-Grundlagen - Lektionen, Dateien und Wiederherstellung](https://claude.ai/artifact/PW4CTA9PEgtvTBMUbaC3dc).

- Stand einer Lektion erst nach dem Prüfblock mit `OK` auf angelegt setzen.
- Bei `FAILED` das Verzeichnis umbenennen, nie löschen, dann Original-Block ausführen.
- Erst das Original suchen, dann neu bauen: ein Neubau hat andere Hashes.

## Fragen und Antworten

### F1: Wie liest man die Testbench von L01, was heißt `l01 dut (...)`?

Eine Testbench ist ein **Prüfstand**: Sie baut den Prüfling ein, legt Signale an und liest die Ausgänge ab. Sie hat selbst keine Ports.

~~~
        tb_l01 (Pruefstand)
   +--------------------------------------+
   |   reg x --->+-----------+---> wire y |
   |   reg s --->| dut (l01) |---> wire z |
   |             |           |---> wire w |
   |             +-----------+            |
   |   initial: setzt x, s, wartet,       |
   |            druckt y, z, w            |
   +--------------------------------------+
~~~

| Zeile | Bedeutung |
| :--- | :--- |
| `module tb_l01;` | Modul ohne Ports; niemand baut es ein → Icarus macht es zum obersten Modul |
| `reg [3:0] x; reg s;` | Signale, die die TB selbst treibt. `reg`, weil sie im `initial`-Block Werte bekommen; `reg` heißt hier „Variable, die ihren Wert hält“, **kein** Flipflop |
| `wire [3:0] y, z, w;` | Leitungen, an denen die TB abliest; getrieben vom Prüfling, speichern nichts |
| `integer n;` | Zählvariable der Simulation, keine Hardware |
| `l01 dut (.x(x), …);` | **Einbau (Instanziierung):** `l01` = welcher Bauplan, `dut` = Name dieses Exemplars (device under test), `.x(x)` = Port x des Moduls mit dem TB-Signal x verbinden |
| `initial begin … end` | Ablauf, der einmal zur Zeit 0 startet und Zeile für Zeile läuft; nur Simulation |
| `s = 1'b0;` | `1'b0` = 1 Bit, binär, Wert 0; `4'b0011` = 4 Bit, binär 0011 |
| `for (n = 0; n < 4; n = n + 1)` | Schleife n = 0 … 3 (kein `n++` in Verilog) |
| `x = n; #1;` | Zahl n als 4-Bit-Muster an x; `#1` = 1 Zeiteinheit warten, damit die `assign` reagiert haben, bevor gedruckt wird |
| `$display("…%b…", …)` | druckt; `%b` = binär, Bit für Bit, MSB links; `x` = unbekannt, `z` = nicht getrieben |
| `s = 1'bx;` | absichtlich unbekannt – gibt es nur in der Simulation |
| `$finish;` | Simulation beenden |

Laufen lassen: `iverilog -o l01.vvp l01.v tb_l01.v` übersetzt (`-o` = Ausgabedatei, Fehler mit Zeilennummer), `vvp -n l01.vvp` führt aus (`-n` = bei `$finish` ohne Rückfrage beenden). Die Abschlusszeile `$finish called at 6` nennt die Simulationszeit (sechsmal `#1`).

### F2: Was ist ein Vektor?

Ein **Bündel paralleler Leitungen unter einem Namen**, wie ein Bus oder Flachbandkabel – nicht der Vektor der Mathematik.

~~~
x = 4'b0110        [3:0]: linke Zahl = MSB, rechte = LSB, Breite 3-0+1 = 4
x[3] = 0   (Wertigkeit 8)
x[2] = 1   (Wertigkeit 4)
x[1] = 1   (Wertigkeit 2)
x[0] = 0   (Wertigkeit 1)   -> Zahl 6
~~~

| Schreibweise | Bedeutung | x = 0110 |
| :--- | :--- | :--- |
| `x` | alle Leitungen | 0110 (= 6) |
| `x[2]` | Bitauswahl | 1 |
| `x[2:1]` | Teilauswahl | 11 |

- Operatoren wie `~` wirken **bitweise**: `assign y = ~x;` sind vier unabhängige Inverter.
- `assign z = s ? y : x;` sind **vier Umschalter nebeneinander am selben s** – jedes Bit wird für sich entschieden (Schlüssel zur x-Regel).
- Horizont: Nummerierung frei (`[0:3]`, `[7:4]`), üblich ist `[N-1:0]`; `reg [7:0] mem [0:15];` ist ein **Array** aus 16 Vektoren (Speicher), kein breiterer Vektor; ungleiche Breiten werden stillschweigend mit 0 aufgefüllt oder abgeschnitten (→ L03); in Vivado erscheint ein Vektor als Bus, nach der Synthese als Einzelnetze.

### F3: Wird `assign` parallel ausgeführt?

Ja. Jedes `assign` ist eine **dauernd bestehende Verbindung** (continuous assignment); alle gelten gleichzeitig, die Reihenfolge im Text ist egal – ein Schaltplan hat keine Zeilenreihenfolge.

| | `assign` (Modul) | `initial begin … end` (TB) |
| :--- | :--- | :--- |
| Art | Hardware-Beschreibung | kleines Programm |
| Ausführung | immer, alle gleichzeitig | einmal, Zeile für Zeile |
| Reihenfolge im Text | egal | entscheidend |
| synthetisierbar | ja | nein |

Der Simulator ahmt die Gleichzeitigkeit **ereignisgesteuert** nach: Ändert sich eine rechte Seite, wird das `assign` neu berechnet; ändert sich dadurch dessen linke Seite, folgen die davon abhängigen – alles in null Simulationszeit (**Delta-Zyklen**). Darum das `#1` vor `$display`.

Horizont:
- Im FPGA gibt es statt Delta-Zyklen echte Laufzeiten (LUT ~0,1–0,5 ns plus Verdrahtung) → Glitches, die die Simulation ohne `#` nicht zeigt.
- `assign a = ~a;` hängt den Simulator in endlosen Delta-Zyklen; in Hardware ist es ein Oszillator – der Ringoszillator aus Projekt 20.
- Mehrere `always`-Blöcke laufen ebenfalls parallel zueinander; nur das Innere eines Blocks läuft nacheinander.

### F4: Läuft es sequentiell, wenn man `assign` weglässt?

Nein. Auf Modulebene ist `y = ~x;` ein **Syntaxfehler** (Icarus: `syntax error`, `Invalid module instantiation` – der Parser hält `y` für einen Modulnamen). Zuweisungen mit `=` ohne `assign` gibt es nur **innerhalb** von `initial`/`always`; dort läuft der Code Zeile für Zeile:

~~~verilog
always @(*) begin        // neu ausfuehren, wenn sich ein gelesenes Signal aendert
    y = ~x;
    z = s ? y : x;
end
~~~

Das ist dieselbe kombinatorische Hardware wie zwei `assign` – **sequentiell geschrieben, nicht sequentiell in Hardware**. Vertauscht man die Zeilen (z zuerst), hinkt z in der Simulation hinterher, die Synthese baut aber die richtige Schaltung ohne Warnung → Mismatch (in L01b als Variante C nachgestellt).

| Ort | Verhalten |
| :--- | :--- |
| Modulebene (`assign`, Instanzen, mehrere `always`) | alles gleichzeitig, Reihenfolge egal |
| innerhalb eines `always`/`initial` | Zeile für Zeile, Reihenfolge entscheidend |
| echte zeitliche Abfolge in Hardware | nur mit Takt und Flipflops |

### F5: Das Denkmodell – drei Arten von Code, `=` gegen `<=`

| Art | Schreibweise | Was entsteht | Wann ändert sich der Ausgang? |
| :- | :--- | :--- | :--- |
| 1 | `assign y = …;` | Logik (Gatter, LUTs), kein Speicher | sofort |
| 2 | `always @(*)` mit `=` | dieselbe Logik | sofort |
| 3 | `always @(posedge clk)` mit `<=` | Flipflops | nur bei der steigenden Taktflanke |
| TB | `initial` | nichts, nur Simulation | Ablaufprogramm |

Begriffe: „Kombinatorisch“: Ausgang nur von den aktuellen Eingängen abhängig. „Sequentiell“: auch von der Vorgeschichte – mit Takt und Speicher, nicht „Zeile für Zeile“.

| | `=` (blockierend) | `<=` (nicht blockierend) |
| :--- | :--- | :--- |
| Wirkung | Wert gilt sofort, die nächste Zeile sieht ihn | erst alle rechten Seiten mit den alten Werten lesen, dann alle gleichzeitig zuweisen |
| Bild | Rechenzettel | Foto im Moment der Flanke, dann schalten alle FFs zugleich |
| Regel | in `always @(*)` | in `always @(posedge clk)` |

## Merksätze

- `assign` und mehrere `always`-Blöcke gelten gleichzeitig; die Reihenfolge im Text ist egal.
- Innerhalb eines `always`/`initial` zählt die Reihenfolge (Zeile für Zeile).
- „Sequentiell“ heißt in der Digitaltechnik *mit Takt und Speicher*, nicht *Zeile für Zeile*.
- Kombinatorische Logik braucht keinen Takt und rechnet sofort (im Chip: ns Laufzeit).
- `=` in `always @(*)`, `<=` in `always @(posedge clk)`: Foto aller rechten Seiten, dann schalten alle FFs gleichzeitig.
- Ein FF hält seinen Wert zwischen den Flanken.
- `x` heißt: hängt von etwas Unbekanntem ab. `? :` ist genau, `if` ist X-optimistisch.
- Ohne `#`-Laufzeiten zeigt die Simulation keine Glitches; im Chip gibt es sie (statischer Hazard).
- Auf Modulebene ist `y = ~x;` ohne `assign` ein Syntaxfehler.
- Eine TB zuerst ab dem Anfang des `initial`-Blocks lesen: Was dort nicht gesetzt wird, ist `x`.
- Block geliefert ist nicht Datei vorhanden: nach jedem Block die `OK`-Zeilen ansehen.

## Glossar

| Begriff | Bedeutung |
| :--- | :--- |
| Vektor | Bündel paralleler Leitungen unter einem Namen, `[MSB:LSB]` |
| MSB / LSB | höchst- / niederwertigstes Bit |
| DUT | device under test, die eingebaute Instanz in der TB |
| Instanziierung | Einbau eines Moduls: `l01 dut (.x(x), …);` |
| kombinatorisch | Ausgang nur von aktuellen Eingängen abhängig |
| sequentiell | Ausgang auch von der Vorgeschichte abhängig (FF, Takt) |
| Delta-Zyklus | Rechenschritt des Simulators in null Simulationszeit |
| Glitch / Hazard | kurzzeitig falscher Ausgang durch Laufzeitunterschiede |
| Konsensterm | logisch überflüssiges Glied, das einen statischen Hazard verhindert |
| Mismatch | Simulation und Synthese verhalten sich verschieden |
| Pipeline | Kette von FFs, jede Stufe kostet einen Takt |
| X-optimistisch | behandelt `x` wie einen bekannten Wert (z. B. `if`: x = falsch) und kann so Fehler verstecken |
| blockierend / nicht blockierend | `=` gilt sofort / `<=` wird am Ende des Zeitschritts für alle gleichzeitig übernommen |
| task | Unterprogramm der TB; der Aufruf wirkt, als stünde sein Text an dieser Stelle |
| continuous assignment | `assign`: dauernd bestehende Verbindung statt einmal ausgeführter Befehl |
