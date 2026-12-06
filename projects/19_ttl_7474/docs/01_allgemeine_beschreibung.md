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

Jedes Gatter ist im FPGA ein Register, das in jedem Takt den NAND seiner Eingänge aus dem vorigen Takt übernimmt. Ein Gatterschritt dauert also 10 ns (`rtl/ttl7474_nand.v`).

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

## Verhaltensmodell

`rtl/ttl7474_beh.v` übernimmt das Modell aus dem alten Kern von Projekt 19: Q lädt D an der Flanke, PRE_n/CLR_n wirken kombinatorisch. Setup- und Hold-Fenster sind in Takten einstellbar (`setup_win`, `hold_win`); bei einer Verletzung bestimmt die Policy das Ergebnis (halten, 0, 1, Zufall). Werden PRE_n und CLR_n gleichzeitig losgelassen, gewinnt deterministisch CLR.

Mit Fenster 0/0 übernimmt das Verhaltensmodell einen D-Wechsel im Flankentakt sofort, das Gattermodell behält bei D = 1→0 den alten Wert. Mit Setup-Fenster 2 und Policy „halten“ stimmen beide überein. Abweichungen zählt `MISM_CNT`, und zwar einmal pro Ereignis, auch wenn das Gatter danach kurz unruhig wird.

## Kette FF1 → FF2

`chain = 1` verbindet FF2.D mit Q1 und FF2.CP mit CP1. Q2 folgt Q1 eine Flanke später: der klassische 2-FF-Synchronisierer aus zwei Hälften desselben Chips.

## Erkenntnisse aus dem Board-Betrieb

- **Rennen über AXI:** Werden D1 und CP1 in **einem** Schreibzugriff gesetzt, erreichen sie das Gatter im selben Takt, und das Gatter schwingt. Das Backend schreibt deshalb mehrere Pins einzeln (PRE/CLR, dann D, zuletzt CP); der Knopf „Rennen“ macht es absichtlich in einem Zugriff.
- **`struct.pack_into` schreibt erst Nullen:** CPython füllt beim Packen den Zielbereich zuerst mit 0 und schreibt dann byteweise. Über `/dev/mem` stand PINS dadurch ~2 µs auf 0, also PRE_n = CLR_n = 0 an beiden FFs. Das Event-Log zeigte es mit Zeitstempel (207 Takte). Seitdem greift `common/py/fpga_common.DevMemRegFile` über eine 32-Bit-`memoryview` zu.
- **soft_reset als CLR:** Ein harter Reset der Gatterregister bei anliegendem CP = 1 wäre selbst ein Rennen. `soft_reset` zieht deshalb 8 Takte lang CLR_n auf beiden FFs; die Gatter schwingen sauber auf Q = 0 ein.
- **Keine asynchronen Flipflops:** PRE_n und CLR_n wirken asynchron zum *modellierten* Takt CP, sind im FPGA aber gewöhnliche synchrone Logik. Das Design hat 0 FDCE/FDPE und 0 Latches; `build.tcl` bricht sonst ab.
