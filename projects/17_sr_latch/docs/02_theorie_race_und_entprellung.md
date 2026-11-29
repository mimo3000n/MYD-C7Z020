# Theorie: NOR-, NAND- & Gated-SR-Latch, Race-Condition & Entprellung

## Bistabile Grundschaltung vs. Flip-Flop

Ein **SR-Latch** ist zustandsgesteuert (pegelaktiv) und besitzt keinen eigenen Takt-Flankeneingang. Zustandsänderungen wirken sofort bei passendem Eingangszustand (bzw. bei freigegebenem `EN`-Signal im Gated-Modus).

- **NOR-SR-Latch (Active-High):** `S=1` setzt `Q=1`, `R=1` setzt `Q=0`, `S=R=0` hält, `S=R=1` erzwingt `Q=0` und `/Q=0` (`INVALID`).
- **NAND-SR-Latch (Active-Low):** `/S=0` setzt `Q=1`, `/R=0` setzt `Q=0`, `/S=/R=1` hält, `/S=/R=0` erzwingt `Q=1` und `/Q=1` (`INVALID`).
- **Gated-SR-Latch:** Ein Enable-Signal `EN` schaltet die Set-/Reset-Eingänge frei (`EN=0` -> `LOCKED`, hält den Zustand).

## Race-Condition & Metastabilität

Wird ein aktiver/verbotener Zustand gleichzeitig aufgehoben (`11 -> 00` bei NOR bzw. `00 -> 11` bei NAND), entsteht eine **Race-Condition** zwischen beiden Rückkopplungszweigen. In realer Hardware entscheidet der minimale Laufzeit- und Gattervorsprung, welcher Zweig zuerst kippt; bei sehr engem Timing kann Metastabilität auftreten. Im Modell lässt sich die Auflösung über `race_policy` (`Q=0`, `Q=1`, `16-Bit-LFSR`) untersuchen und über `REG_RACE_CNT` zählen.

## Klassische Praxis: Tasterentprellung (SPDT)

Mechanische Kontakte prellen beim Schalten über mehrere Millisekunden. Ein SR-Latch übernimmt den ersten gültigen Kontaktimpuls sofort und ignoriert nachfolgendes Prellen auf demselben Eingang, bis der entgegengesetzte Eingang aktiviert wird. In `17_sr_latch` simuliert `bounce_trig` ein 8-Schritt-Prellmuster (`1,0,1,0,1,1,1,0`) auf `S` oder `R`, sodass der prellende Eingang (`s_eff` / `r_eff`) und das ruhige `Q` im Web-Dashboard sichtbar werden.
