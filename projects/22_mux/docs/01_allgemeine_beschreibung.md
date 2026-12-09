# 22_mux — Allgemeine Beschreibung

## Was ein Multiplexer ist

Ein Multiplexer (Mux) ist ein **Umschalter**: Ein Auswahlsignal `sel` legt fest, welcher von n Dateneingängen am Ausgang erscheint. Mit k Auswahlbits wählt er aus 2^k Eingängen – ein mux2 braucht 1 Bit, ein mux4 2 Bit.

| sel | mux4-Ausgang |
| :-: | :-: |
| 00 | d0 |
| 01 | d1 |
| 10 | d2 |
| 11 | d3 |

Der Name kommt aus der Nachrichtentechnik: Mehrere Signale teilen sich nacheinander eine Leitung („multiplex“). Genau das zeigt das Dashboard, wenn nur `sel` vom Auto-Zähler kommt: Der Mux gibt d0, d1, d2, d3 nacheinander aus und macht aus einem parallelen Wort einen seriellen Bitstrom.

## Was der Kern enthält

| Instanz | Schreibweise | Ausgang |
| :--- | :--- | :--- |
| `u_mux2` | `s ? d1 : d0` mit d0, d1, sel[0] | y[0] |
| `u_tern` | verschachteltes `? :` | y[3] |
| `u_case` | `case` in `always @(*)` | y[4] |
| `u_idx` | Index `d[sel]` | y[5] |
| `u_gate` | UND-ODER, Summe von Produkten | y[6] |

Dazu `err`: 1, wenn sich die vier mux4 nicht einig sind. Das Gerüst zählt die Takte mit `err = 1` in `ERR_CNT`.

Eingänge: `d[3:0] = x[3:0]`, `sel[1:0] = x[5:4]`. Sie kommen wahlweise von den Bit-Schaltern im Dashboard oder vom Auto-Zähler (Knopf „A“ je Bit), der bis zu 100 MHz schnell alle Kombinationen durchläuft.

## Die zentrale Beobachtung

**Vier Schreibweisen, eine Hardware.** Vivado macht aus jeder der vier mux4 genau **eine LUT6** – auch aus der Gatterform. Ein FPGA hat keine Gatter, nur Wahrheitstabellen. Und ein mux4 (4 Daten + 2 Auswahl = 6 Eingänge) passt exakt in eine LUT6, weil eine LUT6 intern selbst ein 64:1-Mux ist: Die 6 Eingänge wählen eine von 64 gespeicherten Zellen.

**In der Simulation verhalten sie sich verschieden**, sobald `sel` unbekannt (`x`) ist:

| Schreibweise | Verhalten bei `sel = x` |
| :--- | :--- |
| `? :` | genau: x nur, wo das Ergebnis wirklich unbestimmt ist |
| `case`, `d[sel]` | pessimistisch: immer x |
| UND-ODER | je nach Werten 0 oder x |
| (`if`, zum Vergleich) | optimistisch: x zählt als 0 – kann Fehler verstecken |

Die Testbench druckt dazu eine X-Tabelle; erklärt ist sie in [05](05_mux_core_zeile_fuer_zeile.md#gemessen).

## Am Board

- Der Auto-Zähler läuft mit 100 MHz über alle 64 Kombinationen: `ERR_CNT` bleibt 0 (≈ 1,4 × 10⁹ Schritte gemessen). Kurz nach jedem Wechsel sind sich die Varianten wegen unterschiedlicher Leitungslängen für Bruchteile einer Nanosekunde uneinig, aber `err` wird erst an der nächsten Taktflanke abgetastet – dann ist alles eingeschwungen.
- Alle fünf Ausgänge und sel liegen auf PMOD J13 (Belegung in [02](02_verilog_deep_dive.md#j13-belegung)). Diese Pfade laufen kombinatorisch zum Pin, damit ein Logikanalysator auch Glitches sehen kann.

## Ausblick

Stufe 2 baut den mux2 aus einzelnen Gatter-LUTs nach (mit und ohne Konsensterm) und verlängert den /sel-Pfad mit einer Verzögerungskette – dann wird der statische Hazard am DSLogic messbar. Weitere Ideen stehen in [05, „Mögliche Erweiterungen“](05_mux_core_zeile_fuer_zeile.md#mögliche-erweiterungen).
