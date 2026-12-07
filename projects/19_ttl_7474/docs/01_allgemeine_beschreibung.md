# 19_ttl_7474 — Allgemeine Beschreibung

*English version: [en/01_general_description.md](en/01_general_description.md)*

Der 74x74 enthält zwei flankengesteuerte D-Flipflops mit asynchronem Preset und Clear (beide aktiv low). Projekt 19 bildet jede Hälfte zweimal nach: als **6-NAND-Gattermodell** mit Gatterlaufzeit und als **Verhaltensmodell** mit Setup-/Hold-Fenster. Beide laufen parallel auf denselben Eingängen; wo sie sich unterscheiden, zählt `MISM_CNT`.

Projekt 18 baute das D-Flipflop als Master-Slave aus zwei D-Latches. Der 7474 ist anders aufgebaut: drei verkoppelte SR-Latches aus sechs NAND3. Setup, Hold, Laufzeit und Metastabilität ergeben sich hier aus der Struktur, statt als Parameter vorgegeben zu werden.

## Der Baustein

![74HC74 im PDIP-14-Gehäuse, Draufsicht mit Pinbelegung](images/74hc74_pinout.svg)

Zwei unabhängige D-Flipflops in einem 14-poligen Gehäuse, Pin 7 = GND, Pin 14 = VCC. Die Kerbe markiert die Seite von Pin 1, gezählt wird von dort gegen den Uhrzeigersinn. Genau dieses Gehäuse kommt in Phase 2 aufs Steckbrett an PMOD J13. Die HC-Familie arbeitet von 2 V bis 6 V und läuft damit direkt an den 3,3 V des PMOD.

## Die 6-NAND-Struktur (Logikbild SN7474)

| Gatter | Eingänge | Rolle |
| :---: | :--- | :--- |
| G1 | PRE_n, G4, G2 | Eingangs-Latch oben |
| G2 | G1, CLR_n, CP | /S für den Ausgangs-Latch |
| G3 | G2, CP, G4 | /R für den Ausgangs-Latch |
| G4 | G3, CLR_n, D | Eingangs-Latch unten, liest D |
| G5 = Q | PRE_n, G2, G6 | Ausgangs-Latch |
| G6 = /Q | G5, G3, CLR_n | Ausgangs-Latch |

Bei CP = 0 sind G2 = G3 = 1, der Ausgangs-Latch hält, und G4/G1 folgen D (G4 = /D, G1 = D). Steigt CP, fällt genau einer von G2 oder G3 auf 0 und setzt den Ausgangs-Latch. Danach sperrt das gefallene Gatter seinen Nachbarn: D kann sich bei CP = 1 beliebig ändern, Q bleibt.

Jedes Gatter ist im FPGA ein Register, das in jedem Takt den NAND seiner Eingänge aus dem vorigen Takt übernimmt. Ein Gatterschritt dauert also 10 ns (`rtl/ttl7474_nand.v`). Standard ist eine Laufzeit von einem Schritt; ab HW `0x1902` lässt sie sich verlängern (Abschnitt „Gatterlaufzeit“).

## Funktionstabelle (Datenblatt)

| PRE_n | CLR_n | CP | D | Q | /Q |
| :---: | :---: | :---: | :---: | :---: | :---: |
| L | H | X | X | H | L |
| H | L | X | X | L | H |
| L | L | X | X | H* | H* |
| H | H | ↑ | H | H | L |
| H | H | ↑ | L | L | H |
| H | H | L | X | Q0 | /Q0 |

H*: Q und /Q sind beide 1. Dieser Zustand bleibt nicht stehen, sobald PRE_n und CLR_n wieder 1 sind.

## Was das Gattermodell zeigt (Simulation und Board gleich)

| Größe | Wert (Gatterschritte à 10 ns) | Ursache |
| :--- | :---: | :--- |
| CP→Q steigend (t_PLH) | 2 | G2 fällt, dann G5 |
| CP→Q fallend (t_PHL) | 3 | G3 fällt, dann G6, dann G5 |
| Setup für D = 1 | 1 | D muss G4 durchlaufen haben |
| Setup für D = 0 | 2 | D muss G4 **und** G1 durchlaufen haben |
| Hold | 0 | das gefallene Gatter sperrt sofort |

Das Datenblatt des SN74LS74 zeigt dieselbe Asymmetrie: t_PHL ist größer als t_PLH, und D = 0 braucht mehr Setup-Zeit als D = 1.

Der dritte Eingang von G3 (G4) wirkt im eingeschwungenen Zustand überflüssig. Er verhindert aber einen Glitch auf /Q, wenn bei Q = 1 noch einmal D = 1 getaktet wird. Die Testbench prüft das (A6), und eine Gegenprobe ohne diese Leitung fällt genau dort durch.

## Rennen und Metastabilität

Fällt der D-Wechsel genau in den kritischen Gatterschritt (D = 1 im Flankentakt, D = 0 einen Schritt davor), landet der Ausgangs-Latch in Q = /Q und **schwingt im Idealmodell endlos** mit 20 ns Periode. Dasselbe passiert, wenn PRE_n und CLR_n gleichzeitig losgelassen werden. Ein Gatter mit unendlich genauer Symmetrie kommt aus dem labilen Gleichgewicht nie heraus; erst Rauschen entscheidet.

Mit `jit_en` setzt jedes Gatter in jedem Schritt mit Wahrscheinlichkeit p einen Schritt aus (xorshift64). Dann löst sich jedes Rennen auf, und zwar nach einer zufälligen Zeit. Gemessen am Board, je 3000 Rennen (`hw_smoke.sh --runs 3000 --jit-p N`):

| p je Gatter | P(Q = 1) | τ (Schritte) | τ (ns) | nach 64 Schritten ungelöst |
| :---: | :---: | :---: | :---: | :---: |
| 1/2 | 0,572 | 2,74 | 27,4 | 0 |
| 1/4 | 0,671 | 2,11 | 21,1 | 0 |
| 1/8 | 0,802 | 4,30 | 43,0 | 0 |
| 1/16 | 0,889 | 8,09 – 8,60 | 81 – 86 | 2 (erwartet 1,1 – 1,8) |

- **Exponentielles Ausklingen:** Die Wahrscheinlichkeit, nach t noch unentschieden zu sein, folgt e^(−t/τ). Daraus kommt die bekannte MTBF-Formel für Synchronisierer, MTBF = e^(t_r/τ) / (T₀ · f_clk · f_data). Die zwei ungelösten Fälle bei p = 1/16 sind keine Störung, sondern genau diese Statistik.
- **τ hat ein Minimum:** Mehr Rauschen bricht die Symmetrie schneller (τ sinkt), mehr Aussetzer verlangsamen aber jedes Gatter (τ steigt wieder). Bei p = 1/2 schaltet ein Gatter im Mittel nur jeden zweiten Schritt.
- **P(Q = 1) ist nicht 0,5:** Die 6-NAND-Struktur ist nicht symmetrisch. Je schwächer das Rauschen, desto stärker entscheidet die Struktur.

## Gatterlaufzeit: Transport oder Trägheit

Ab HW `0x1902` gilt für alle zwölf Gatter eine gemeinsame Laufzeit von n Schritten (CTRL `[15:12]`, 1 … 15; 0 wirkt wie 1). CTRL `[7]` wählt, wie ein Gatter diese Laufzeit umsetzt:

- **Transport:** Der Ausgang ist der NAND-Wert von vor n Schritten (14-Bit-Schieberegister je Gatter). Jeder Puls kommt durch, auch einer von einem Schritt.
- **Trägheit (inertial):** Ein Gatter übernimmt einen neuen Wert erst, wenn er n Schritte ohne Unterbrechung anlag (Zähler je Gatter). Kürzere Pulse verschluckt es. Echte CMOS-Gatter verhalten sich näherungsweise so, weil eine Lastkapazität erst umgeladen werden muss.

Bei n = 1 sind beide Modelle gleich und entsprechen genau `0x1901`. Mit n wachsen Vorlauf (16 + 16n) und Nachlauf (48 + 16n) des Stimulus, die Schwing-Grenze (256n Schritte) und die Dauer von `soft_reset` (8n Takte).

**Rennfenster bei n = 4** (Sweep D → 1, Offset −16 … +12, Simulation, Mock und Board gleich):

| Modell | Muster | Offsets, die schwingen |
| :--- | :--- | :---: |
| Transport | `N×13 X×7 A×9` | −3 … +3 |
| Trägheit | `N×16 X A×12` | nur 0 |

Mit Transport laufen bei Offsets nahe der Flanke Teilpulse durch die Latches und lösen ein Rennen aus. Mit Trägheit werden sie verschluckt, das kritische Fenster bleibt ein einziger Schritt breit wie bei n = 1. Dasselbe zeigt ein CP-Puls von 2 Schritten bei n = 4: Mit Transport erfasst er den Ausgangs-Latch, und der schwingt ohne Rauschen endlos; mit Trägheit passiert nichts. Werden PRE_n und CLR_n gleichzeitig losgelassen, schwingen beide Modelle, denn hier gibt es keinen kurzen Puls zum Herausfiltern, sondern einen symmetrischen Konflikt.

**Metastabilität und Laufzeit** (Board, Jitter p = 1/4, je 1000 Rennen über `/api/meta`):

| n | Modell | τ (Schritte) | τ (Laufzeiten) | P(Q = 1) | ungelöst |
| :---: | :--- | :---: | :---: | :---: | :---: |
| 1 | beide | 2,21 | 2,21 | 0,679 | 0 |
| 2 | Transport | 7,10 | 3,55 | 0,878 | 0 |
| 4 | Transport | 19,67 | 4,92 | 0,982 | 12 |
| 8 | Transport | 52,83 | 6,60 | 0,990 | 98 |
| 2 | Trägheit | 2,70 | 1,35 | 0,625 | 0 |
| 4 | Trägheit | 3,76 | 0,94 | 0,557 | 0 |
| 8 | Trägheit | 5,60 | 0,70 | 0,497 | 0 |

- **Die zwei Modelle laufen auseinander:** Mit Transport wächst τ etwa wie 2,4 · n^1,5 Schritte, auch in Laufzeiten gerechnet wird das Auflösen langsamer. Mit Trägheit wächst τ nur etwa wie 1,9 · √n Schritte und fällt in Laufzeiten unter 1. Beide Gesetze sind aus vier Punkten angepasst, nicht hergeleitet.
- **Deutung:** Mit Transport kann die Rückkopplungsschleife ein Muster aus mehreren kurzen Pulsen tragen, die einzeln absterben müssen. Mit Trägheit überlebt in der Schleife nur, was mindestens n Schritte lang ist; ein Rennen entscheidet sich meist innerhalb einer Laufzeit.
- **P(Q = 1):** Mit Transport bestimmt die unsymmetrische 6-NAND-Struktur das Ergebnis fast vollständig (0,99 bei n = 8). Mit Trägheit nähert sich P(Q = 1) dem Wert 0,5, das Rauschen entscheidet.
- **MTBF:** Der Nachlauf wächst linear mit n, τ mit Transport aber mit n^1,5. Deshalb bleiben bei n = 8 98 von 1000 Rennen ungelöst. Für Synchronisierer gilt dasselbe: Langsamere Gatter verlangen eine überproportional längere Auflösezeit.
- **Histogramm:** Bei n = 4 mit Trägheit ist die Verteilung zweigipflig. Ein Teil der Rennen löst sich nach wenigen Schritten, der Rest erst ab etwa 5n; gefittet wird ab k = 5n (Screenshot 08 in [03](03_web_dashboard.md)).

## Laufzeit je Gatter und Flanke (ab HW 0x1903)

Mit GDLY (0x40, Bit 31) bekommt jedes Gatter G1 … G6 eine eigene Laufzeit für die steigende und die fallende Flanke, je 1 … 4 Schritte; FF1 und FF2 teilen sich die Werte. Die gemeinsame Laufzeit aus CTRL gilt dann nicht.

- **Transport mit zwei Flanken:** Der Ausgang ist `tap(↑) ODER tap(↓)`, wenn die steigende Laufzeit nicht länger ist als die fallende, sonst `tap(↑) UND tap(↓)`. Eine steigende Flanke erscheint nach ↑ Schritten, eine fallende nach ↓ Schritten; ein Puls, der kürzer ist als der Unterschied, wird verschluckt. So verhalten sich auch VHDL- und Verilog-Simulatoren mit getrennten Anstiegs- und Abfallzeiten.
- **Trägheit:** Der neue Wert muss ↑ Schritte (nach 1) bzw. ↓ Schritte (nach 0) ohne Unterbrechung anliegen.
- Stimulus und Schwing-Grenze rechnen dann fest mit n = 4, der τ-Fit beginnt bei 5 × der mittleren eingestellten Laufzeit.

**Messreihe am Board** (Sweep D → 1, −8 … +8, ohne Jitter; dann 1000 Rennen mit p = 1/4 in der Mitte des Fensters; „↑/↓“ für das eine geänderte Gatter, alle anderen 1/1):

| Einstellung | Rennfenster | P(Q = 1) | τ (Schritte) |
| :--- | :---: | :---: | :---: |
| alle 1/1 | 0 | 0,68 | 2,4 |
| G1 3/3 · G2 3/3 · G4 3/3 | 0 | 0,70 · 0,70 · 0,67 | 3,9 · 3,9 · 4,2 |
| G3 3/3 | **+2** | 0,78 | 3,3 |
| G1 4/1 · G2 1/4 | 0 | **0,52 · 0,52** | 2,7 · 2,7 |
| G3 4/1 | 0 | 0,64 | 2,3 |
| G4 1/4 | **−3** | **0,35** | 3,0 |
| G1 1/4 · G2 4/1 · G3 1/4 · G4 4/1 | **keines** | – | – |
| G5, G6 (3/3, 4/1, 1/4) | 0 | 0,66 … 0,69 | 2,3 … 3,0 |

- **Nur die Eingangslatches entscheiden.** G5/G6 übernehmen das Ergebnis bloß. Gegenprobe mit 3000 Rennen: alle 1/1 0,677 und 0,683, G5 3/3 0,664, G6 3/3 0,685 (je ±0,009) – kein Unterschied über das Rauschen hinaus. Im Mock sind die Werte bei gleichem Zufallsstrom exakt gleich.
- **G1/G2 verhalten sich spiegelbildlich:** Ein langsames Steigen von G1 wirkt wie ein langsames Fallen von G2 (beide 0,52), und G1 1/4 löscht das Fenster genauso wie G2 4/1. G1 und G2 bilden zusammen den Latch auf der CP-Seite. Beim Paar G3/G4 löschen G3 1/4 und G4 4/1 das Fenster; die beiden anderen Richtungen sind nicht spiegelbildlich (G3 4/1 bleibt bei 0, G4 1/4 springt auf −3).
- **Fenster verschieben oder Wahrscheinlichkeit kippen:** Bei G3/G4 verschieben die Laufzeiten vor allem Setup und Hold. Nur bei G1/G2 bleibt das Fenster stehen, und P(Q = 1) rückt trotzdem gegen 0,5 – das ist eine Bevorzugung im eigentlichen Sinn. Wer bei festem Offset eine Bevorzugung misst, muss deshalb erst prüfen, ob sich nicht einfach das Fenster bewegt hat.
- **Wenn das Fenster verschwindet,** schwingt bei Schrittauflösung (10 ns) kein Offset mehr. Ein echter Chip hätte trotzdem ein Fenster, es wäre nur schmaler als ein Schritt.
- **τ** wächst, wenn ein langsames Gatter in der Rückkopplungsschleife eines Eingangslatches liegt (3/3 in G1 … G4: 3,3 … 4,2). Eine einzelne langsame Flanke abseits des Rennens ändert τ kaum.

## Unruhe-Profil (ab HW 0x1904)

Für FF1 hält der Kern bei jedem Stimulus fest, **wo** und **wie lange** es unruhig war: Wechsel je Gatter (6 × 5 Bit), den Takt des letzten Wechsels im Eingangslatch G1 … G4 und im Ausgangslatch G5/G6 sowie die unruhigen Schritte mit G2 = 0 (G2 = 0 setzt Q = 1). `/api/meta` fasst das über alle aufgelösten Rennen zusammen.

**Messreihe am Board** (Rennen D → 1 bei p = 1/4, je 1000 Rennen, Transport n = 8: 300; Zeiten in Takten nach der CP-Flanke):

| Einstellung | P(Q = 1) | Wechsel G1 · G2 · G3 · G4 · G5 · G6 | Eingang ruhig | Ausgang danach (min … max) | P(Q = 1) wenn G2 meist 0 / sonst |
| :--- | :---: | :--- | :---: | :---: | :---: |
| alle 1/1 | 0,70 | 1,6 · 1,2 · **2,2 · 2,2** · 1,0 · 0,9 | 5,4 | +1,8 (−7 … 7) | 1,0 (89) / 0,67 (911) |
| G1 4/1 | 0,51 | 0,8 · 0,7 · 2,0 · 2,0 · 0,6 · 0,6 | 6,7 | +2,3 (−6 … 9) | 1,0 (2) / 0,51 (998) |
| G3 4/1 | 0,63 | 1,4 · 1,1 · 2,7 · 2,6 · 0,9 · 1,0 | 6,6 | +0,9 (−5 … 7) | 1,0 (303) / 0,47 (697) |
| G4 1/4, Offset −3 | 0,32 | 0,8 · 0,6 · 1,6 · 1,3 · 0,5 · 0,5 | 4,4 | +0,4 (−9 … 7) | 1,0 (28) / 0,31 (972) |
| G5 3/3 | 0,67 | 1,7 · 1,3 · 2,2 · 2,2 · 1,1 · 0,9 | 5,4 | **+4,6** (0 … 10) | 1,0 (468) / 0,37 (532) |
| Transport n = 8 | 1,00 | 7,5 · 7,3 · 8,5 · 9,3 · 6,3 · 6,6 | 99,6 | +8,0 (−25 … 30) | 1,0 / 1,0 |

- **Das Rennen läuft im Eingangslatch.** G3/G4 wechseln etwa doppelt so oft wie G5/G6, am Board wie im Mock.
- **Ein langsames G5 verschiebt nur den Ausgang.** Mit G5 3/3 wird der Eingangslatch genauso früh ruhig (5,4), der Ausgang aber 2,8 Takte später. Das ist die zeitliche Seite von „nur die Eingangslatches entscheiden“.
- **„Ausgang danach“ kann negativ sein.** G1 oder G4 wechseln manchmal noch, wenn Q längst ruhig ist; diese Wechsel erreichen Q nicht mehr.
- **G2 sagt den Ausgang nur in eine Richtung voraus.** Ist G2 während der Unruhe meist 0, endet das Rennen in allen Einstellungen mit Q = 1. Das Umgekehrte gilt nicht. Mit G5 3/3 steigt der Anteil „G2 meist 0“ von 9 % auf 47 %, weil die Unruhe am langsamen Ausgang länger dauert, während G2 schon 0 ist.
- **Schwingungszüge gibt es erst bei langen Laufzeiten.** Bei Einheitslaufzeit wechselt Q im Mittel nur etwa einmal; eine „Frequenz“ ist dort nicht messbar. Mit Transport n = 8 wechseln die Gatter 6 … 9-mal in rund 100 Takten. Grob überschlagen ist das eine Periode von etwa 22 Takten, also 2 … 3 Laufzeiten.

## Verhaltensmodell

`rtl/ttl7474_beh.v` übernimmt das Modell aus dem alten Kern von Projekt 19: Q lädt D an der Flanke, PRE_n/CLR_n wirken kombinatorisch. Setup- und Hold-Fenster sind in Takten einstellbar (`setup_win`, `hold_win`); bei einer Verletzung bestimmt die Policy das Ergebnis (halten, 0, 1, Zufall). Werden PRE_n und CLR_n gleichzeitig losgelassen, gewinnt deterministisch CLR.

Mit Fenster 0/0 übernimmt das Verhaltensmodell einen D-Wechsel im Flankentakt sofort, das Gattermodell behält bei D = 1→0 den alten Wert. Mit Setup-Fenster 2 und Policy „halten“ stimmen beide überein. Abweichungen zählt `MISM_CNT`, und zwar einmal pro Ereignis, auch wenn das Gatter danach kurz unruhig wird.

## Kette FF1 → FF2

`chain = 1` verbindet FF2.D mit Q1 und FF2.CP mit CP1. Q2 folgt Q1 eine Flanke später: der klassische 2-FF-Synchronisierer aus zwei Hälften desselben Chips.

## Erkenntnisse aus dem Board-Betrieb

- **Rennen über AXI:** Werden D1 und CP1 in **einem** Schreibzugriff gesetzt, erreichen sie das Gatter im selben Takt, und das Gatter schwingt. Das Backend schreibt deshalb mehrere Pins einzeln (PRE/CLR, dann D, zuletzt CP); der Knopf „Rennen“ macht es absichtlich in einem Zugriff.
- **`struct.pack_into` schreibt erst Nullen:** CPython füllt beim Packen den Zielbereich zuerst mit 0 und schreibt dann byteweise. Über `/dev/mem` stand PINS dadurch ~2 µs auf 0, also PRE_n = CLR_n = 0 an beiden FFs. Das Event-Log zeigte es mit Zeitstempel (207 Takte). Seitdem greift `common/py/fpga_common.DevMemRegFile` über eine 32-Bit-`memoryview` zu.
- **soft_reset als CLR:** Ein harter Reset der Gatterregister bei anliegendem CP = 1 wäre selbst ein Rennen. `soft_reset` zieht deshalb 8 · n Takte lang CLR_n auf beiden FFs (n = Gatterlaufzeit); die Gatter schwingen sauber auf Q = 0 ein.
- **Keine asynchronen Flipflops:** PRE_n und CLR_n wirken asynchron zum *modellierten* Takt CP, sind im FPGA aber gewöhnliche synchrone Logik. Das Design hat 0 FDCE/FDPE und 0 Latches; `build.tcl` bricht sonst ab.
