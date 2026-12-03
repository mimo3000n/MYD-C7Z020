# 20_cdc_ringosc — Allgemeine Beschreibung und Messergebnisse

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

## 5. Nächste Schritte

| Idee | Was es zeigt |
| :--- | :--- |
| Ring per Pblock an zwei Orte legen | BTI-Hypothese, Frequenz abhängig vom Ort |
| A/B-FFs per `LOC` weit auseinander | Δt wächst messbar mit dem Abstand: Laufzeit über den Chip |
| Feinerer RNG-Sweep exp 10 … 13 | Lage des Übergangs, daraus effektives Phasenrauschen |
| PMOD: echter Taster (Projekt 18 als Vergleich) | echtes Prellen mit 10-ns-Auflösung |
| PMOD: Loopback-Kabel mit geteiltem Ring | asynchrones Signal durch echte IO-Buffer |
| PMOD: fremder Takt (ESP32, Funktionsgenerator) | Schwebung nahe Vielfachen von 100 MHz |
