# 99_bbtpl — Vorlage für die Grundbaustein-Projekte (MYD-C7Z020-V2)

Schlanke Vorlage für die Projekte 22–29 (Mux, Decoder, Addierer, Vergleicher, Schieberegister, Zähler, Zustandsautomat). Sie ist selbst lauffähig (Sim, Mock, Screenshots, Build) und wird mit `common/scripts/new_project.sh --from 99_bbtpl NN name` kopiert. Abgeleitet aus 18_d_flipflop, ohne Stimulus-Generator, 6-NAND-Ansicht und BIST.

Der Kern ist ein Platzhalter (`y = ~x`). Im neuen Projekt wird nur er ersetzt, das Gerüst bleibt.

## Aufbau

| Teil | Datei | Aufgabe |
| :--- | :--- | :--- |
| Lernkern | `rtl/bbtpl_core.v` | Ports `x[15:0]`, `cfg[7:0]`, `tick` → `y[15:0]`, `err`, `aux[31:0]`, `la[6:0]` |
| Gerüst | `rtl/axi_bbtpl.v` | AXI4-Lite, Auto-Zähler mit Bitverteilung (PDEP), Event-Log, `la[7:0]` auf J13 |
| Tests | `tb/tb_bbtpl.v`, `tb/tb_axi_bbtpl.v` | erschöpfend bzw. Registerkarte; `scripts/sim.sh` findet alle `tb_*.v` |
| Gegenprobe | `` `ifdef BUG_xxx `` in rtl/ oder tb/ | `sim.sh` verlangt, dass mindestens eine Testbench scheitert |
| Latch-Übung | `` `ifdef LATCH_xxx `` in rtl/ | `sim.sh` verlangt mit Yosys ein Latch; ohne Makro keins |
| Backend | `sw/bbtpl_web.py` | `IO_SPEC` (Bitfelder) und `core_model()` (Mock) — beides projektspezifisch |
| Dashboard | `sw/web_ui/index.html` | Bit-Schalter und LEDs aus `IO_SPEC`, Auto-Zähler, Wahrheitstabelle, Event-Log |
| Build | `vivado/build.tcl`, `cell_count.tcl`, `pmod_j13_la.xdc` | Checks als Variablen oben (`EXPECT_FDCE`, `EXPECT_CELLS`), Zellen je Instanz in `cells.rpt` |

## Registerkarte (Basis `0x43C00000`)

| Offs. | Name | Inhalt |
| :-: | :--- | :--- |
| 0x00 | CTRL | [0] run, [6] soft_reset W1P, [7] clear_cnt W1P, [8] step W1P, [16:12] div (Schritt alle 2^div Takte) |
| 0x04 | INPUTS | [15:0] x, [31:16] mask (1 = Bit vom Auto-Zähler) |
| 0x08 | STATUS | [15:0] y (registriert), [31:16] event_seq |
| 0x0C | ERR_CNT | Takte mit `err = 1` |
| 0x10 | APPLIED | [15:0] x am Kern, [31:16] Auto-Zähler |
| 0x14 | LA_CFG | [7:0] cfg an den Kern |
| 0x18–0x30 | VERSION, BUILD_TS, EVT_STATUS/TS/DATA/CTRL, TIME_NOW | wie 18 |
| 0x34 | AUX | Kern-Ausgang `aux` |
| 0x38 | AUTO_CNT | Auto-Zähler, 32 Bit |
| 0x3C | SNAP | [31:16] x, [15:0] y aus demselben Takt, in einem Zugriff (für Tabellen bei laufendem Zähler) |

**Auto-Zähler:** Die Zählerbits werden der Reihe nach auf die gesetzten mask-Bits verteilt (wie der x86-Befehl PDEP). Mit `mask = 0x0030` landet Zähler[1:0] auf x[5:4], der Rest von x kommt aus INPUTS. So lassen sich beliebige Eingänge erschöpfend durchlaufen, während andere fest stehen. x wird registriert: Alle Eingänge des Kerns ändern sich an derselben Taktflanke, `la[7]` (Trigger) steigt mit.

**SNAP:** STATUS und APPLIED getrennt zu lesen ergibt bei laufendem Zähler unpassende Paare (zwei AXI-Zugriffe liegen ~1 µs auseinander, dazwischen 100 Zählschritte; y hinkt x außerdem einen Takt nach). SNAP liefert x und das daraus berechnete y in einem Wort.

**Events:** Jede Änderung von y erzeugt einen Eintrag. Läuft der Zähler, wird nur `err` protokolliert (sonst läuft die FIFO über), mit zwei Takten Nachlauf für die Pipeline Zähler → x → y.

## J13 (DSLogic)

Pins wie in 20_cdc_ringosc: la[0..7] = J13-1, 3, 5, 7, 2, 4, 6, 8. Pin 9/10 GND, 11/12 3,3 V, Pin 1 am Dreieck. `la[6:0]` kommt vom Kern, `la[7]` ist der Trigger. Signale, deren Glitches man sehen will, gehen kombinatorisch zum Pin; ein FF davor würde sie filtern.

## Neues Projekt ableiten

1. `common/scripts/new_project.sh -n --from 99_bbtpl NN name`, dann ohne `-n`.
2. `rtl/<name>_core.v`: Lernkern, Ports beibehalten. `tb/tb_<name>.v`: erschöpfend, mit `BUG_`-Gegenprobe.
3. `sw/<name>_web.py`: `IO_SPEC` und `core_model()` anpassen. `test_sw.sh` prüft Lage der Felder und das Modell gegen das Backend.
4. `vivado/build.tcl`: `EXPECT_*` oben anpassen. `pmod_j13_la.xdc`: Belegung im Kommentar.
5. `scripts/screenshot_hook.py`: Validatoren und Bilder. `index.html`: Schaltbild-SVG.
6. Doku 01–05. Die Hinweise auf `0x99……` aus new_project.sh abarbeiten.

`common/scripts/test_common.sh` prüft, dass die geplanten Projektnamen den Namenstest gegen diese Vorlage bestehen. Diese Namen dürfen deshalb nirgends in der Vorlage stehen (außer in docs/), auch nicht in Kommentaren oder in dieser Datei.
