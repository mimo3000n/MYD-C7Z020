# 18_d_flipflop — Allgemeine Beschreibung

Projekt 18 baut auf `17_sr_latch` und den gemeinsamen Bausteinen in `projects/common/` auf. Es führt vom pegelgesteuerten D-Latch zum flankengesteuerten D-Flipflop und zeigt dabei, woher Setup- und Hold-Zeit kommen.

## Grundidee

Alles läuft synchron im 100-MHz-Takt `S_AXI_ACLK`. Der Takt des Flipflops ist ein **logischer Takt** `CLK` (Register `en_in`). Er wird nie als echter Takt verwendet: Seine steigende Flanke wird zum 1-Takt-Impuls `clk_edge`, der als Enable wirkt. `Single-Step` erzeugt denselben Impuls. So bleibt die statische Timing-Analyse sauber.

Alle Eingänge (D, CLK, RST) laufen durch einen 2-FF-Synchronisierer. Weil D und CLK gleich verzögert werden, bleibt ihr zeitlicher Abstand erhalten.

## Betriebsmodi

**Modus 0 — D-Latch.** Bei EN=1 folgt Q dem Eingang D (transparent), bei EN=0 hält Q. Ein prellendes D läuft bei EN=1 bis Q durch.

**Modus 1 — Master-Slave.** Zwei Latches hintereinander. Der Master ist bei CLK=0 transparent und folgt D, der Slave hält. An der steigenden Flanke schließt der Master, der Slave übernimmt seinen Wert. Q ändert sich nur an der Flanke, eine Änderung von D bei CLK=1 erreicht Q nicht. Das ist der Schritt vom Latch zum Flipflop, dieselbe Idee wie beim Master-Slave-JK-Flipflop in Projekt 15.

**Modus 2 — FDRE.** Das D-Flipflop der 7-Series mit synchronem Reset R und Clock-Enable CE:

| Flanke | R | CE | Q danach |
| :---: | :---: | :---: | :--- |
| nein | x | x | hält |
| ja | 1 | x | 0 (R hat Vorrang vor CE) |
| ja | 0 | 0 | hält |
| ja | 0 | 1 | D |

**Modus 3 — FDRE vs. FDCE.** Mit `ASYNC_RST=0` wirkt RST wie in Modus 2 erst an der Flanke. Mit `ASYNC_RST=1` übernimmt ein FDCE: sein `CLR` löscht Q sofort, ohne Flanke. Nach dem Ende von CLR lädt die nächste Flanke wieder normal.

## Setup/Hold-Modell

Ein echtes Flipflop braucht D eine Setup-Zeit vor und eine Hold-Zeit nach der Flanke stabil. Projekt 18 bildet das in Takten zu 10 ns nach (`setup_win`, `hold_win`, je 0–15):

- **Setup-Verletzung:** D hat sich weniger als `setup_win` Takte vor der Flanke (oder an ihr) geändert.
- **Hold-Verletzung:** D ändert sich 1 bis `hold_win` Takte nach der Flanke.
- Ausgewertet wird nur an **aktiven** Flanken (Modus 1 immer, Modus 2/3 nur mit CE=1). Pro Flanke wird höchstens eine Verletzung gezählt.

Bei einer Verletzung wählt `viol_policy` das Ergebnis: 0 = alten Wert halten, 1 = 0, 2 = 1, 3 = Zufall aus einem 16-Bit-LFSR. Das ist ein Modell der Metastabilität, keine echte: Im AXI-Pfad kann keine reale Setup-/Hold-Verletzung entstehen.

## Stimulus-Generator (ab HW `0x1802_0000`)

Über den Browser liegen zwischen zwei Zugriffen Millisekunden, das Fenster ist aber höchstens 150 ns lang. Darum erzeugt die Hardware den Test selbst: Nach `arm` übernimmt eine Zustandsmaschine D und CLK direkt hinter dem Synchronisierer.

| Phase | Dauer | D | CLK |
| :--- | :--- | :--- | :--- |
| PRE | 32 Takte | Gegenwert des Ziels | 0 |
| RUN | bis zum späteren Ereignis | wechselt zum Zeitpunkt t_D aufs Ziel | steigt zum Zeitpunkt t_E auf 1 |
| POST | 32 Takte | Ziel | 1 |

`offset = t_D − t_E`: negativ heißt D wechselt **vor** der Flanke (Setup-Seite), positiv **nach** ihr (Hold-Seite). Am Ende steht CLK auf 1, darum erzeugt das Zurückschalten auf die Register keine zusätzliche Flanke. Ein Sweep über die Offsets zeigt das Fenster direkt, bei Setup 4 / Hold 3:

| offset | −8…−4 | −3…0 | +1…+3 | +4…+8 |
| :--- | :---: | :---: | :---: | :---: |
| Ergebnis | Q = neuer Wert | **Setup** | **Hold** | Q = alter Wert |

Auf dem Board gemessen (HW `0x18020000`, Modus 2, CE=1, Policy 0): genau dieses Muster, 7 Verletzungen in 17 Pulsen. Seit HW `0x18050000` hat der Stimulus Vorrang: Solange er läuft, wirkt ein Prell-Burst weder auf D noch auf RST noch auf die Latch-Freigabe in Modus 0 (`bounce_eff = bounce_active && !stim_act`); der Burst läuft im Hintergrund weiter und greift danach wieder. Bis `0x18040001` überschrieb das prellende D den Stimulus.

**Zufall in der Verletzung (Policy 3).** Mit Policy 3 setzt eine Verletzung Q auf ein Bit aus einem 16-Bit-LFSR. `/api/sweep` mit `repeat` wiederholt jeden Offset und zählt, wie oft Q=1 wurde: außerhalb des Fensters immer 0 % oder 100 %, in den Verletzungen um 50 %. So sieht man, dass das Ergebnis einer Verletzung nicht vorhersagbar ist, auch wenn das Modell selbst deterministisch rechnet. Auf dem Board (HW `0x18050000`, ×32, Modus 1, Fenster 4/3) ergaben die sieben Verletzungszellen 53, 53, 53, 50, 66, 47 und 41 %. Bei 32 Läufen streut ein fairer Münzwurf um etwa ±9 Prozentpunkte (Standardabweichung √(32·0,25)/32 ≈ 8,8 %), die Werte passen also zu p = 0,5.

## Event-Log

Jede Änderung des Statusworts schreibt die Hardware mit 32-Bit-Zeitstempel (10 ns) in ein FIFO mit 64 Einträgen (`common/rtl/evt_log.v`, LUTRAM). Das Dashboard liest es über `EVT_*`-Register aus.

**Sticky Flag oder Ereignis?** `viol_flag` (Bit 7) und `cdc_flag` (Bit 8) bleiben nach der ersten Verletzung bzw. dem ersten D-Wechsel stehen, bis `clear_cnt` sie löscht. Für Kachel und Setup/Hold-Wächter ist das gewollt, so geht keine Verletzung verloren. Im Event-Log würde es aber jedes spätere Event als Verletzung markieren. Ab HW `0x18030000` kippen deshalb `viol_tgl` (Bit 9) bei jeder Verletzung und `cdc_tgl` (Bit 10) bei jedem Wechsel von `d_in`. Jedes Kippen ändert das Statuswort und erzeugt damit ein eigenes Event. Ein Event ist genau dann eine Verletzung, wenn sein Bit 9 vom vorherigen Event abweicht. Die Toggle-Bits hängen nur an `rst_n`, `clear_cnt` und Soft-Reset lassen sie stehen.
