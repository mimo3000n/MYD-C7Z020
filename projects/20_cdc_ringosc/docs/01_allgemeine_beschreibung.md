# 20_cdc_ringosc — Allgemeine Beschreibung und Messergebnisse

*English version: [en/01_general_description.md](en/01_general_description.md)*

## 1. Warum ein Ringoszillator

Ein Synchronisierer schützt vor Signalen, deren Flanken in keiner festen Beziehung zum Takt stehen. Auf dem MYD-C7Z020 ist so ein Signal schwer zu bekommen: `FCLK0–3`, die ARM-Takte und damit auch jedes GPIO, das Linux toggelt, stammen aus demselben PS-Referenzquarz. Ein AXI-Schreibzugriff (wie der „Taster“ im Dashboard) läuft ohnehin synchron zu `clk_fpga_0`.

Ein Ringoszillator ist dagegen eine echte unabhängige Quelle: eine ungerade Zahl von Invertern im Kreis, deren Frequenz nur von den Laufzeiten der LUTs und Leitungen abhängt, also von Platzierung, Temperatur und VCCINT. Hier sind es 15 Invertierungen. Bei f ≈ 108,5 MHz ergibt sich eine Laufzeit von 1 / (2 · 15 · f) ≈ **307 ps pro Stufe** für LUT und Leitung zusammen.

Der Ring darf nur einen einzigen Zweck als Takt haben: den Teiler `ro_div` (24 Bit). Alles andere sieht ihn als Datensignal hinter Synchronisierern.

## 2. Was gemessen wird

| Messung | Prinzip |
| :--- | :--- |
| Frequenz | `ro/16` über 2-FF-Synchronisierer, steigende Flanken je 1 s Torzeit |
| Flanken hinter dem Synchronisierer | `async_q = ro_div[k]` toggelt mit f / 2<sup>k</sup>, gezählt im Messfenster |
| Abtastfenster Δt | zwei parallele erste Stufen A und B tasten dasselbe `async_q` ab; gezählt werden Takte mit A ≠ B |
| Zufall | Rohbits aus `ro_div[0]` alle 2<sup>exp</sup> Takte, Von-Neumann-Korrektur |
| Drift | Frequenz gegen XADC-Temperatur und VCCINT, linearer Fit |

### 2.1 Aliasing bei k = 0

Bei k = 0 toggelt `async_q` mit 108,6 M Flanken/s, öfter als der Synchronisierer mit 100 MHz abtasten kann (Nyquist). Der abgetastete Pegel wechselt dann nur in einem Teil der Takte. Mit x = (Flankenrate / f<sub>s</sub>) mod 2 ist die gezählte Rate f<sub>s</sub> · x für x ≤ 1 und f<sub>s</sub> · (2 − x) darüber, bei k = 0 also **2 · f<sub>s</sub> − f ≈ 91,4 M/s**. Gemessen: 914 307 145 Flanken in 10 s, erwartet 914 417 312 (mit f = 108,558 MHz aus dem k=5-Lauf), Abweichung −120 ppm. Ab k = 1 (54 M Flanken/s) zählt der Synchronisierer jede Flanke: 542 748 087 gegen 542 782 640 erwartet (−64 ppm, das ist die Frequenzdrift während der Messung).

Eine Folge davon: Im Aliasing-Bereich wirkt ein Frequenzfehler verstärkt und mit umgekehrtem Vorzeichen auf die Zählung (Faktor f / (2 · f<sub>s</sub> − f) ≈ 1,19).

### 2.2 Das Abtastfenster zwischen A und B

Fällt eine Flanke von `async_q` zwischen die Abtastzeitpunkte von A und B, sind die beiden einen Takt lang uneinig. Die Wahrscheinlichkeit dafür ist pro Flanke Δt / T<sub>clk</sub>. Umgestellt:

> **Δt = uneinig ÷ wahre Flanken × 10 ns**, wahre Flanken = f / 2<sup>k</sup> × Dauer

Die *wahre* Flankenzahl kommt aus der gemessenen Ringfrequenz, nicht aus `CDC_CNT`, sonst wäre k = 0 durch das Aliasing verfälscht.

| k | Flanken/s | wahre Flanken (10 s) | uneinig | Δt |
| :-: | ---: | ---: | ---: | ---: |
| 0 (2 FF) | 108,6 M | 1 085 582 688 | 10 043 939 | 92,52 ps |
| 0 (1 FF) | 108,5 M | 1 085 471 040 | 10 065 015 | 92,73 ps |
| 1 | 54,3 M | 542 782 640 (wahr; gezählt 542 748 087) | 4 971 673 | 91,60 ps |
| 5 | 3,39 M | 33 924 459 | 313 902 | 92,53 ps |

Vier Messungen über einen Faktor 32 in der Flankenrate liefern **92,5 ± 1 ps**. Der statistische Fehler ist bei Millionen Ereignissen winzig (≈ 0,03 ps bei k = 0). Die Streuung von ±1 ps ist ein kleiner systematischer Effekt.

Was Δt bedeutet: den Unterschied der Laufzeiten von `async_q` zu den beiden FFs plus den Unterschied der Taktankunft an A und B, so wie Vivado sie platziert hat. Das ist **nicht** das Metastabilitätsfenster eines FFs. Das liegt bei der 7-Series um Größenordnungen darunter.

Die eigentliche Lehre: Bei k = 0 sind A und B in **1,1 % aller Takte** uneinig, obwohl beide „dasselbe“ asynchrone Bit synchronisieren. Deshalb verteilt man ein asynchrones Signal nie auf zwei getrennte Synchronisierer (Reconvergence). Logik, die beide Kopien auswertet, sieht Zustände, die es nie gab. Vivado meldet diese Schaltung richtig als `CDC-1 … unknown CDC circuitry`. Hier ist sie gewollt und mit `create_waiver` dokumentiert.

### 2.3 1 FF gegen 2 FF

Im 1-FF-Modus zählt der Pfad direkt hinter der ersten Stufe. Gemessen bei k = 0: 914 346 802 gegen 914 307 145 Flanken. Der Unterschied von 0,004 % erklärt sich vollständig aus der Ringfrequenz in diesem Moment (108,547 statt 108,558 MHz). Metastabilität, die bis in die Zählung durchschlägt, ist in 9 · 10⁸ Flanken **nicht sichtbar**. Das ist das erwartete Ergebnis und genau der Grund, warum zwei FFs in der Praxis reichen.

## 3. Frequenz, Temperatur und VCCINT

### 3.1 Kurzzeit

Von Torzeit zu Torzeit (1 s) schwankt die Frequenz um etwa ±50 ppm. Dazu kommen einzelne Einbrüche bis −900 ppm für genau eine Torzeit, zu schnell für Temperatur. Wahrscheinlich sind es kurze Spannungseinbrüche durch Last auf PS oder DDR, die das XADC mit seiner Mittelung (VCCINT 1,0034 ± 0,0008 V, ein LSB) nicht auflöst. Das Dashboard markiert solche Einbrüche rot.

### 3.2 Temperaturkoeffizient

| Messung | Punkte | Temperaturspanne | Fit |
| :--- | ---: | ---: | ---: |
| Föhn-Versuch 16:39 | 542 | 3,4 °C | −563 ppm/°C |
| Screenshot-Lauf 17:33 | 86 | 1,1 °C | −1024 ppm/°C |

Das Vorzeichen ist eindeutig: LUT-Laufzeiten werden mit der Temperatur länger, die Frequenz sinkt. Der Betrag ist noch unsicher, denn die Spannen sind klein gegen die XADC-Auflösung von 0,12 °C und gegen die Einbrüche. Eine Nebenentdeckung: Der Föhn hat den Chip *gekühlt* (49,8 → 48,2 °C). Luft, die nach einigen Zentimetern auf unter 50 °C abgekühlt ist, nimmt einem 50 °C warmen Chip Wärme ab. Für einen echten Heizversuch den Föhn sehr nah halten oder das Board abdecken.

Nachtrag 05.12.2026: Beim langsamen Erwärmen ohne Heizer (Board abgedeckt, 10 min, ΔT 1,23 °C) ergab der Fit nur ≈ −85 ppm/°C, bei einer Unsicherheit von grob ±100 ppm/°C. Temperatur und VCCINT laufen dabei gemeinsam und sind im Fit schlecht zu trennen. Die Föhn-Werte stammen aus kurzen Abkühlphasen und sind vermutlich ebenfalls von der Spannung beeinflusst (Abschnitt 6.3).

### 3.3 Offene Frage: Langzeitdrift

| Zeit | Frequenz | Temperatur |
| :--- | ---: | ---: |
| 16:11 (erstes Einschalten) | 108,63 MHz | 49,5–50,1 °C |
| 16:12–16:13 | 108,55 MHz | – |
| 16:30 | 108,47 MHz | 49,5 °C |
| 16:39 | 108,49 MHz (Mittel) | 49,0 °C |
| 17:00 (nach 15 min aus) | 108,49 → 108,45 MHz | 48,7 °C |
| 17:33 | 108,40 MHz | 49,8 °C |

Der Rückgang um ≈ −1600 ppm in den ersten Minuten passt weder zur Temperatur (die Frequenz müsste bei 49 °C sogar höher liegen) noch zu VCCINT. Ausgeschlossen sind Eigenerwärmung (kein Sprung im Sekundenbereich nach dem Einschalten) und BTI *mit* Erholung (nach 15 min Pause keine höhere Startfrequenz). Möglich ist der *bleibende* Anteil von BTI bei der allerersten Belastung genau dieser Transistoren. Prüfbar mit einem Build, der den Ring per Pblock in eine unbenutzte Region legt: Startet er dort hoch und fällt in den ersten Minuten, ist BTI wahrscheinlich.

Stand 06.12.2026: Seit HW 0x20030000 liegen beide Ringe per `LOC` fest (DUT `SLICE_X80Y130–133`, REF `X80Y136–139`), und REF läuft als Vergleich mit. Mit `dut_dc` lässt sich DUT außerhalb der Messtore parken (DC-Stress). Der eigentliche Langzeitversuch über Stunden steht noch aus. Die Heizer-Messungen in Abschnitt 6 zeigen aber, dass schon wenige Millivolt örtlicher Spannungsabfall Tausende ppm ausmachen. Als Ursache der −1600 ppm kommt deshalb neben BTI auch eine geänderte Last auf PS oder DDR in Frage.

## 4. Zufall aus dem Jitter

![RNG-Sweep vom Board](images/05_20_cdc_ringosc.png)

| Abtastabstand | exp | Korrelation benachbarter Bits |
| ---: | :-: | ---: |
| 10 ns | 0 | +0,62 |
| 40 ns | 2 | +0,85 |
| 160 ns | 4 | −0,88 |
| 640 ns | 6 | −0,64 |
| 2,56 µs | 8 | −0,10 |
| 5,12 µs | 9 | +0,28 |
| 10,2 µs | 10 | −0,19 |
| 20,5 µs | 11 | −0,18 |
| 41 µs | 12 | −0,05 |
| 82 µs | 13 | +0,02 |
| 164 µs | 14 | ±0,00 |
| 328 µs | 15 | +0,02 |

(Screenshot-Lauf 17:33, 8 s pro Punkt; zwei frühere Läufe mit 20 s pro Punkt zeigen denselben Verlauf.)

Der Anteil der Einsen liegt überall bei 0,50, denn Von Neumann entfernt den *Bias*. Gegen *Korrelation* hilft er nicht. Bei kurzen Abständen dreht sich die Phase zwischen Ring und Takt pro Abtastung fast deterministisch um denselben Bruchteil weiter. Die Bits folgen einem Muster (Schwebung), und das Vorzeichen der Korrelation springt mit dem Bruchteil (+0,85 bei exp 2, −0,88 bei exp 4, +0,28 bei exp 9).

Zufällig wird es erst, wenn die Unsicherheit der Phase über ein Abtastintervall einen merklichen Teil der Periode von ro/2 (18,4 ns) erreicht. Mit weißem Periodenjitter allein bräuchte das grob eine Drittelsekunde. Beobachtet wird der Übergang aber bei 20–80 µs. Plausibel ist, dass langsame Frequenzschwankungen (Versorgung, Temperatur, 1/f-Rauschen) dominieren: 50–100 ppm über 80 µs ergeben 4–8 ns Phasenfehler. Das ist eine Schätzung, kein Beweis.

Folgen:

- Brauchbar (nach diesen einfachen Tests) erst ab exp ≈ 13, also ≈ 3000 Bit/s.
- Wenn die Zufälligkeit aus Schwankungen der Versorgung stammt, kann man sie von außen beeinflussen. Veröffentlichte Angriffe auf Ringoszillator-TRNGs durch Frequenzinjektion zeigen genau das (Markettos & Moore, CHES 2009). Echte TRNGs kombinieren viele Ringe oder nutzen spezielle Schaltungen und laufende Gesundheitstests.
- Das Modell im Mock (Phase + 100 ppm Frequenzrauschen) trifft den Verlauf und macht eine Vorhersage: Bei exp 8 sollte die Von-Neumann-Ausbeute fast null sein (0,01 statt 0,25), weil fast nur gleiche Bitpaare entstehen. Die Ausbeute zeigt das Dashboard als violette Kurve.

## 5. Zweiter Ring und Messung von außen

### 5.1 REF, Messtor und DC-Stress (ab HW 0x20030000)

REF ist ein baugleicher zweiter Ring mit eigenem 4-Bit-Teiler, drei Zeilen oberhalb von DUT. Beide werden in derselben Torzeit gezählt (`REF_CNT`, im Messtor zusätzlich `S_DUT`/`S_REF`). Das Verhältnis f<sub>DUT</sub>/f<sub>REF</sub> ist frei vom Fehler des 100-MHz-Takts, und alles, was beide Ringe gleich trifft, kürzt sich heraus. REF läuft ≈ 6900 ppm schneller als DUT, obwohl beide gleich aufgebaut und gleich platziert sind: Fertigungsstreuung. Mit der festen Platzierung läuft DUT mit ≈ 150,9 MHz statt der früheren ≈ 108,5 MHz (≈ 221 statt 307 ps pro Stufe): Die Laufzeit hängt stark von der Verdrahtung ab.

Messtor: Jede 2<sup>`meas_exp`</sup>-te Torzeit ist ein Messtor. Mit `dut_dc` steht DUT außerhalb der Messtore still, das ist DC-Stress für einen BTI-Versuch. REF läuft wahlweise gar nicht, nur im Messtor (`ref_burst`) oder dauernd (`ref_cont`).

### 5.2 Logikanalysator an J13

Acht Signale gehen auf PMOD J13 (LVCMOS33, `vivado/pmod_j13_la.xdc`). Auf diesem Board sind Pin 9/10 GND und Pin 11/12 3,3 V, Pin 1 liegt am Dreieck. Das weicht vom Digilent-Standard ab, also vor dem Anklemmen den Schaltplan prüfen.

| J13 | Signal | J13 | Signal |
| :-: | :--- | :-: | :--- |
| 1 | `async_q` | 2 | REF ÷ 1024 |
| 3 | `sync_lvl` | 4 | Messtor |
| 5 | Takt 100 MHz über `ODDR` | 6 | Heizphase (Lock-in-Referenz) |
| 7 | DUT ÷ 1024 | 8 | Messfenster läuft |

Messung 04.12.2026 (HW 0x20030000, DSView 1 GHz, je 74 Flanken): Der Synchronisierer übernimmt an der ersten Taktflanke nach der asynchronen Flanke, jedes weitere FF kostet genau einen Takt. Im 1-FF-Modus zählte das Skript 0 Pin-Takte (21,6 %, Phase 0–0,2 T) oder 1 (78,4 %), im 2-FF-Modus 1 (28,4 %, 0–0,3 T) oder 2 (71,6 %). Die Grenze ist der Abtastzeitpunkt an den Pins, etwa 2–3 ns hinter der Taktflanke. Metastabilität bleibt unsichtbar, sie wirkt im ps-Bereich. Auswertung: `scripts/la_latency.py`.

Nebenbefund: Im Stream Mode mit 100 MHz Abtastung erschien der 100-MHz-Takt als Schwebungsmuster. Der Analysator tastet einen fremden Takt ab und liest nahe der Flanke zufällige Werte, also genau das CDC-Problem ohne Synchronisierer.

## 6. Heizer: Spannung, Ort und Wärme

Der Heizer besteht aus 4 Gruppen zu je 4096 FF, die in jedem Takt kippen. Jede Gruppe liegt in einem eigenen Pblock in anderem Abstand zu den Ringen (`CHECK-HEAT`):

| Gruppe | Lage (Y) | Abstand zu DUT |
| :-: | :-: | :-: |
| G0 | 109–134 | ≈ 10 Zeilen |
| G1 | 79–104 | ≈ 40 |
| G2 | 45–70 | ≈ 75 |
| G3 | 0–18 | ≈ 120 |

Die Pblocks waren mit 3600 FF-Plätzen zu klein für 4112 FFs je Gruppe; Vivado hat sie deshalb weich gemacht und nicht abgebrochen. Die echte Lage meldet erst `CHECK-HEAT`.

### 6.1 Gruppen-Sequenz: der Ort zählt (04.12.2026, HW 0x20030001)

Das Dashboard schaltet Basis, G0, Pause, … G3, Pause, alle, Pause. Gemessen über J13 (DUT ÷ 1024, REF ÷ 1024, Heizphase) in 10-ms-Fenstern, Auflösung ≈ 2 ppm. „Schnell“ ist das Mittel 10–30 ms nach dem Einschalten, „alt“ der Lauf mit der früheren Platzierung, bei der alle Gruppen weit unten lagen.

| Gruppe | DUT schnell | DUT schnell alt | DUT/REF |
| :-: | ---: | ---: | :-: |
| G0 | −3477 ppm | −965 ppm | 1,19 |
| G1 | −2390 ppm | −897 ppm | 1,19 |
| G2 | −1564 ppm | −883 ppm | 1,13 |
| G3 | −877 ppm | −749 ppm | 1,10 |
| alle | −8154 ppm | −3806 ppm | 1,16 |

- Der schnelle Anteil fällt mit dem Abstand, ≈ 36 ppm pro Zeile zwischen G0 und G1, ≈ 14 ppm zwischen G2 und G3. Dazu kommt ein Sockel von ≈ 600–800 ppm über Regler, Gehäuse und Platine.
- Der XADC sieht in beiden Platzierungen denselben Einbruch von ≈ 2,6 mV. Mit ≈ 1700 ppm/mV aus dem Einzelsprung entsprechen die Ringe aber ≈ 2,2 mV (alt) gegenüber ≈ 4,8 mV (neu). Die Differenz von ≈ 2,2 mV fällt örtlich im VCCINT-Netz ab (IR-Drop), der XADC sieht sie nicht.
- Die Gruppen überlagern sich linear: Die Summe G0–G3 erreicht 98 % von „alle“.
- DUT reagiert 10–19 % stärker als REF auf jede Gruppe. Das ist eine Eigenschaft von DUT, nicht des Orts.

Beim Ausschalten steigt DUT innerhalb von 2 ms, sackt bei 4–6 ms um ≈ 1000 ppm ab und ist nach ≈ 9 ms eingeschwungen: die Nachregelung der Versorgung. Danach folgt die langsame Abkühlung. Auswertung: `scripts/la_heatstep.py`, `scripts/la_heatgroups.py`.

### 6.2 Lock-in: zwei Zeitkonstanten und ein Vorzeichenwechsel (05.12.2026, HW 0x20040000)

Die Grundfrequenz wandert ohne Heizer um ±100 ppm in einigen Sekunden. Wärmeanteile von einigen 100 ppm lassen sich deshalb aus Einzelsprüngen nicht sauber bestimmen. Ab 0x2004 heizt der Heizer periodisch (`heat_per`, Rechteck mit 2<sup>n+20</sup> Takten Periode), J13-6 zeigt die Phase. `scripts/la_lockin.py` faltet den Mitschnitt auf eine mittlere Periode, `scripts/la_fold2tau.py` passt einen Sprung und zwei Zeitkonstanten an. Probe mit künstlichen Daten: Amplituden auf 2–3 %, Zeitkonstanten auf ≈ 10 % getroffen.

Je Gruppe allein, Periode 2,68 s, ≈ 20 Perioden, Werte für DUT:

| Gruppe | schnell (Sprung + τ₁) | langsam (τ₂ ≈ 365 ms) | Rest rms |
| :-: | ---: | ---: | ---: |
| G0 | −3413 ppm | +158 ppm | 34 ppm |
| G1 | −2433 ppm | −79 ppm | 32 ppm |
| G2 | −1714 ppm | −287 ppm | 34 ppm |
| G3 | −804 ppm | −351 ppm | 33 ppm |

- Zwei gemeinsame Zeitkonstanten (τ₁ ≈ 25 ms, τ₂ ≈ 365 ms) passen so gut wie eine Einzelanpassung je Gruppe; der Rest liegt am Rauschboden.
- Der schnelle Anteil bestätigt die Gruppen-Sequenz auf 2–5 %.
- Der langsame Anteil **wechselt mit dem Abstand das Vorzeichen**. Bei den fernen Gruppen ist er die normale Erwärmung (Ring langsamer). Bei G0, wo die Erwärmung am stärksten sein müsste, ist er positiv.
- G0 mit 0,67 s, 2,68 s und 10,7 s Periode liefert dieselben Amplituden (gemeinsam τ₁ ≈ 21 ms, τ₂ ≈ 193 ms). Ein negativer Wärmeanteil wie bei G3 fehlt auch bei 5,4 s Heizdauer.

Folgerung: Es wirken mindestens drei Vorgänge, A (+, ≈ 20 ms, nah), B (+, ≈ 190 ms, nah) und C (−, ≈ 0,5 s, überall). Nahe G0 hebt ein positiver Effekt die Erwärmung auch über Sekunden auf. Die Hypothese „positiver Anteil proportional zum örtlichen Spannungsabfall“ ist widerlegt (G2 hätte −250 bis −180 ppm haben müssen, gemessen −433 ppm im Einzelfit).

Arbeitshypothese, nicht belegt: Die Heiz-FFs ziehen ihren Strom in Spitzen an jeder Taktflanke, und diese dynamischen Einbrüche sind örtlich enger begrenzt als der gleichmäßige Spannungsabfall. Erwärmt sich die Gruppe, schalten ihre Transistoren langsamer, die Spitzen werden flacher, und die Ringe in der Nähe werden wieder schneller, im Takt der Erwärmung.

### 6.3 Temperaturgang ohne Heizer (05.12.2026)

Board abgedeckt, Ring und REF dauernd, Heizer aus, 10 min: ΔT 1,23 °C (≈ 53,4 → 54,6 °C), ΔVCCINT 2,2 mV, Fit ≈ −85 ppm/°C. Die Frequenz wandert dabei um ±150 ppm ohne erkennbaren Trend, das entspricht bei 1,2 °C Hub grob ±100 ppm/°C. Festzuhalten ist nur: Beim langsamen Erwärmen hängt der Ring schwach von der Temperatur ab, eher 0 bis −200 ppm/°C.

Offen: Bei −85 ppm/°C bräuchte der langsame Anteil C von G3 (≈ −350 ppm) etwa 4 °C Erwärmung der Ringe. Ob C wirklich die Chip-Erwärmung ist, bleibt damit offen. Der zweite Durchlauf mit dauernd laufendem G0 steht aus; nach der Arbeitshypothese müsste der Temperaturgang dann deutlich weniger negativ sein.

### 6.4 Lehren

- Ein Heizer ändert Spannung und Temperatur zugleich, hier überwiegt die Spannung deutlich.
- Ein Ringoszillator ist ein empfindlicher Sensor für den örtlichen Spannungsabfall und sieht Vorgänge, die der XADC nicht auflöst.
- Ein zu kleiner Pblock bricht den Build nicht ab, sondern wird weich. Die tatsächliche Platzierung muss geprüft werden.
- Gegen unregelmäßige Drift hilft kein Herausrechnen, sondern eine Messung im eigenen Takt (Lock-in).
- Ein Modell mit zu wenig Zeitkonstanten liefert Mischwerte, die wie ein Trend aussehen können.

## 7. Nächste Schritte

| Idee | Was es zeigt |
| :--- | :--- |
| Temperaturgang mit dauernd laufendem G0, länger und dichter abgedeckt (ΔT ≥ 2 °C) | Arbeitshypothese aus 6.2: mit G0 weniger negativ |
| Langzeitversuch mit `dut_dc` über Stunden, REF als Vergleich | BTI, Herkunft der −1600 ppm |
| A/B-FFs per `LOC` weit auseinander | Δt wächst messbar mit dem Abstand: Laufzeit über den Chip |
| Feinerer RNG-Sweep exp 10 … 13 | Lage des Übergangs, daraus effektives Phasenrauschen |
| PMOD: echter Taster (Projekt 18 als Vergleich) | echtes Prellen mit 10-ns-Auflösung |
| PMOD: fremder Takt (ESP32, Funktionsgenerator) | Schwebung nahe Vielfachen von 100 MHz |
