# 21_alu8_slice — Allgemeine Beschreibung

Projekt 21 baut eine 8-Bit-ALU aus zwei 4-Bit-Scheiben, wie man sie in den 1970ern mit dem **74181** (ALU) und dem **74182** (Carry-Lookahead) aufgebaut hat. Stufe 1 ist das Verhaltensmodell mit vollständigem Test; die Scheiben sind so geschnitten, dass in den nächsten Stufen ein Gattermodell und ein Carry-Lookahead dieselben Anschlüsse bedienen.

## Grundidee: ein Addierer für fast alles

Der 74181 wählt mit seinen S-Leitungen, was am B-Eingang des Addierers ankommt. Dasselbe Prinzip trägt hier 12 der 16 Opcodes:

| OP | Name | B-Eingang der Scheiben | Cin | Bemerkung |
| :---: | :--- | :--- | :---: | :--- |
| 0 / 1 | ADD / ADC | B | 0 / cin | |
| 2 / 3 | SUB / SBC | ~B | 1 / cin | A − B = A + ~B + 1; C = **kein Borgen** |
| 8 / B | LSL / ROL | A | 0 / cin | A + A (74181: „A plus A“); V maskiert |
| D | INC | 00 | 1 | V genau bei A = 7F |
| E | DEC | FF | 0 | A + FF = A − 1 (74181: „A minus 1“); C = 0 nur bei A = 00 |
| F | PASS | 00 | 0 | |
| 4–7 | AND, OR, XOR, NOT | — | — | Logikmodus (74181: M = 1), kein Übertrag |
| 9 / A / C | LSR / ASR / ROR | — | — | Rechtsverbindung, Einschub 0 / A7 / cin; C = A0 |

Die Rechtsverbindung (`sr_in`/`sr_out`) gibt es beim 74181 nicht: er kann nicht nach rechts schieben. Sie ist dem **Am2901** nachempfunden, einer 4-Bit-Scheibe mit eigenem Schieber an beiden Enden.

## Flags

`N Z C V` in ARM-Reihenfolge, dazu `H` (= C4, Übertrag zwischen den Scheiben) und je Scheibe `P`, `G`, `Z`.

- **C und V** sind zwei Lesarten derselben 8 Bit: C meldet einen Überlauf ohne Vorzeichen (Ergebnis > 255 bzw. Borgen), V einen Überlauf mit Vorzeichen (außerhalb −128..127). Im Addierer ist V = c7 ⊕ c8.
- **UPD** (`FLAGS[7:4]`) ist die Schreibmaske: welche Flags eine CPU nach diesem OP übernehmen würde (Spalte „Betroffene Flags“ der Spezifikation 04). Die kombinatorische ALU liefert alle Flags; ob eine CPU C bei AND behält (6502) oder löscht (Z80, x86), entscheidet erst das Flag-Register.

## Abgleich mit 04 und 11

| | `04_alu_8bit` | `11_cpu_8bit` | 21 |
| :--- | :--- | :--- | :--- |
| C nach SUB | kein Borgen (`~tmp[8]`) | **Borgen** (`sub_res[8]`) | wie 04 |
| C bei AND/OR/XOR/NOT | 0 | bleibt stehen | 0, UPD = N Z |
| V | vorhanden, bei LSL/ROL 0 | nicht vorhanden | wie 04 |

Die ALU aus 04 hatte keinen Testbench. Sie läuft hier unverändert als Referenz mit (`tb/ref_alu_8bit_04.v`) und ist damit zum ersten Mal vollständig geprüft: 0 Abweichungen über alle 2 M Vektoren. Für Stufe 4 heißt das: Wer die ALU von 11 gegen diese tauscht, kehrt die Bedeutung von `JC` nach `SUB` um.

## Selbsttest (BIST)

Der BIST treibt **denselben Kern**, den das Dashboard anzeigt, über einen Mux an den Eingängen, vergleicht dessen Ausgänge mit einer eigenen flachen Referenz und bildet eine MISR-Signatur (CRC-32-Polynom `04C11DB7`, Start `FFFFFFFF`). Ein Vektor je Takt: 16 OPs × 2 Cin × 65 536 Paare = 2 097 152 Vektoren in ≈ 21 ms.

Zwei Dinge schützen davor, dass der Test sich selbst bestätigt:

- **Signatur gegen ein drittes Modell:** Python rechnet die Signatur unabhängig nach. Teilen Kern und Referenz denselben Denkfehler, stimmt die Signatur trotzdem nicht.
- **Stuck-at-Injektion mit vorhergesagter Fehlerzahl:** R0 stuck-at-0 bei ADD muss genau 65 536 Fehler liefern, Z stuck-at-1 bei AND genau 2 × (65 536 − 3⁸) = 117 950. Ein BIST, der immer PASS meldet, fällt hier auf.

Die Vorhersage nutzt die Linearität der MISR über GF(2): Die Signatur einer OP-Folge ist M·sig ⊕ C_op je OP (M = 32×32-Matrix für 131 072 Schritte), und ein Stuck-at-Bit ändert jedes Wort um einen Summanden (w & m bzw. ~w & m). `sw/gen_tables.py` erzeugt die Tabellen einmal; das Board rechnet dann 16 Matrixschritte statt 2 M Iterationen.

## Event-Log

Ein Event je Änderung von `STATUS[15:0]` = {Flags, OP, R} im manuellen Pfad. Während des BIST hält die Anzeige den letzten manuellen Stand und das Log ist abgeschaltet; sonst liefe die FIFO mit 64 Plätzen in Mikrosekunden über.
