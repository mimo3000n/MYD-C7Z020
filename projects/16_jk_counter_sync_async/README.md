# Dashboard-Handbuch: 4-Bit JK-Zähler (Synchron vs. Asynchron / Ripple)

**Projekt:** `16_jk_counter_sync_async`  
**Plattform:** MYD-C7Z020-V2 (`xc7z020clg400-1`, `clk_fpga_0 = 100 MHz`)  
**Hardware-Schnittstelle:** AXI4-Lite Slave @ `0x43C00000` (`REG_VERSION = 0x16010001`)  
**Web-Backend:** `sw/jk_counter_web.py` auf `http://192.168.50.2:8080`  
**Frontend:** Responsives `100dvh`-Dashboard (`sw/web_ui/index.html`, `style.css`, `app.js`)

---

## 1. Zweck und technisches Grundprinzip

Das Dashboard visualisiert und steuert in Echtzeit zwei parallel im FPGA implementierte 4-Bit-Zählerbänke, die aus jeweils vier identischen `jk_flipflop_core`-Instanzen ($Q_0 \dots Q_3$) aufgebaut sind:

* **Bank A – Synchroner 4-Bit-JK-Zähler (`jk_counter_sync`):** Alle vier Flip-Flops erhalten dasselbe Clock-Enable-Signal (`clk_ce`). Die Übertragslogik liegt parallel an den $J{=}K$-Eingängen:
  $$J_0 = K_0 = 1, \quad J_1 = K_1 = c_0, \quad J_2 = K_2 = c_0 \cdot c_1, \quad J_3 = K_3 = c_0 \cdot c_1 \cdot c_2$$
  Dabei gilt $c_i = Q_i$ beim Aufwärtszählen (`UP`, `dir = 0`) und $c_i = \bar{Q}_i$ beim Abwärtszählen (`DOWN`, `dir = 1`). Alle beteiligten Bits schalten innerhalb desselben $10\text{ ns}$-Systemtakts gleichzeitig um, wodurch keine fehlerhaften Zwischenzustände (Glitches) entstehen.
* **Bank B – Asynchroner 4-Bit-Ripple-Zähler (`jk_counter_async`):** Alle vier Flip-Flops laufen fest im Toggle-Modus ($J = K = 1$). Nur `FF0` wird direkt getaktet; jede erkannte Übertragsflanke ($Q_i: 1 \to 0$ bei `UP`, bzw. $0 \to 1$ bei `DOWN`) durchläuft eine programmierbare Verzögerungsstufe ($t_{\text{pd}}$), bevor sie `FF(i+1)` anstößt. Das gesamte Design bleibt dabei sauber in der einzelnen $100\text{ MHz}$-Clock-Domain (ohne Gated Clocks) und bildet die reale Gatterlaufzeit deterministisch in Hardware nach.

Im Standardmodus (`COMPARE`) erhalten beide Bänke exakt identische Takt-, Load-, Preset- und Clear-Impulse. So lassen sich Laufzeitunterschiede, transiente Zwischenzustände (z. B. beim Worst-Case-Übergang `0111 -> 1000`) und das maximale Frequenzlimit ($f_{\max}$) von Ripple-Zählern unmittelbar gegenüberstellen.

---

## 2. Gesamtlayout (`100dvh`-Ansicht)

Die Oberfläche ist so dimensioniert, dass sie auf Desktop-Monitoren exakt eine Bildschirmhöhe (`100dvh`) ohne vertikales Scrollen ausfüllt. Sie gliedert sich in eine **Status-Kopfzeile** und ein **2x2-Raster**:

| Bereich | Position | Hauptfunktion |
|---|---|---|
| **Topbar** | Oben (volle Breite) | Projektkennung und 5 Echtzeit-Status-Pills |
| **Live-Schaltplan (Dual-SVG)** | Oben links | Animierte Blockschaltbilder beider Zählerbänke inkl. aktiver $t_{\text{pd}}$-Stufen |
| **Steuerung & Glitch-Trace** | Oben rechts | Dual-Readout, Modus-/Takt-/$t_{\text{pd}}$-Steuerung, Worst-Case-Sprünge und Hardware-Trace |
| **10-Kanal-Waveform** | Unten links | Zeitlicher Vergleich von `CLK`, `SYNC Q0..Q3`, `ASYN Q0..Q3` und `GLITCH`-Band |
| **Zustandstabelle / Yosys-SVG** | Unten rechts | Klickbare 16-Zustands-Referenztabelle und Viewer für generierte Yosys-Schaltpläne |

Auf schmaleren Bildschirmen (unter $1080\text{ px}$ Breite) bricht das 2x2-Raster automatisch in eine einspaltige, scrollbare Ansicht um.

---

## 3. Kopfzeile (Topbar) und Status-Pills

Links stehen Projektnummer (`16`), Titel sowie Hardware-Kurzdaten (`MYD-C7Z020-V2`, `0x43C00000`, `2x4 jk_flipflop_core`). Rechts zeigen fünf farbcodierte Status-Pills den aktuellen Hardware-Zustand:

1. **Modus & Richtung (z. B. `COMPARE · UP`):** Zeigt die aktive Bank-Auswahl (`SYNC`, `ASYNC` oder `COMPARE`) sowie die Zählrichtung (`UP` oder `DOWN`).
2. **Ripple-Status (`RIPPLE IDLE` / `RIPPLE BUSY`):** Leuchtet **amber**, solange mindestens eine Übertragskette (`tpd1`, `tpd2` oder `tpd3`) in Bank B noch läuft.
3. **Vergleichsstatus (`SYNC = ASYNC` / `GLITCH (8!=6)` / `SINGLE BANK`):**
   * **Grün (`SYNC = ASYNC`):** Beide Zählerbänke liefern im `COMPARE`-Modus denselben 4-Bit-Wert.
   * **Rot (`GLITCH (...)`):** `q_sync` und `q_async` weichen aktuell voneinander ab (transiente Ripple-Phase oder Folge eines Overruns).
   * **Grau (`SINGLE BANK`):** Nur Bank A (`SYNC`) oder nur Bank B (`ASYNC`) ist aktiv; ein Vergleich wird ausgeblendet.
4. **Overrun-Warnung (`NO OVERRUN` / `OVERRUN (n)`):** Leuchtet **rot**, sobald ein neuer Haupttakt eintraf, bevor eine laufende Ripple-Verzögerungsstufe abgeschlossen war ($T_{\text{clk}} < 3 \cdot t_{\text{pd}}$ im Worst Case). Zeigt zusätzlich die Gesamtanzahl verlorener Carries aus `REG_OVERRUN_CNT`.
5. **Hardware-Version (`0x16010001`):** Direkt aus `REG_VERSION` (`0x24`) ausgelesen – dient zugleich als Funktionsnachweis, dass das korrekte Bitstream-Design im Zynq-7020 geladen ist.

---

## 4. Quadrant 1 (Oben links): Live-animierter Dual-Schaltplan

Das SVG-Diagramm stellt die beiden Hardware-Topologien direkt übereinander dar und aktualisiert alle Leitungen und Flip-Flop-Zustände im 40-ms-Poll-Takt:

### Oberer Block: Synchroner 4-Bit-JK-Zähler (`SYNC FF0..FF3`)
* **Gemeinsamer Taktbus (`CLK`):** Eine durchgehende Leitung versorgt alle vier Flip-Flops (`▲ CLK`) gleichzeitig. Bei aktivem Taktimpuls leuchtet der gesamte Bus **cyan**.
* **Parallele Carry-Logik (`J=K` & `&`-Gatter):**
  * `FF0` liegt fest auf `1` (grüne Leitung).
  * Die Leitungen vor `FF1`, `FF2` und `FF3` sowie die beiden UND-Gatter (`&`) leuchten **grün**, sobald der jeweilige $J{=}K$-Eingang den logischen Pegel `1` führt – das betreffende Flip-Flop wird also mit der nächsten Taktflanke kippen.
* **Flip-Flop-Zustand:** Ist $Q_i = 1$, leuchten Rahmen, Hintergrund und Ziffer von `SYNC FFi` **grün**; bei $Q_i = 0$ bleiben sie dunkelgrau.

### Unterer Block: Asynchroner Ripple-Zähler (`RIPPLE FF0..FF3`)
* **Fester Toggle-Modus:** Jedes Flip-Flop trägt gut sichtbar `J=K=1`.
* **Verketteter Takt mit `tpd1..tpd3`:** Nur `RIPPLE FF0` hängt direkt am Haupttakt `CLK`. Zwischen benachbarten Stufen sitzen die drei Verzögerungsblöcke `tpd1` ($0 \to 1$), `tpd2` ($1 \to 2$) und `tpd3` ($2 \to 3$).
  * Sobald ein Übertrag durch eine Stufe wandert, färben sich Zuleitung (**amber**) sowie der jeweilige `tpd`-Block und dessen Ausgang (**rot**).
* **Mismatch- & Toggle-Markierung:**
  * Weicht ein einzelnes Bit im `COMPARE`-Modus vom Synchronzähler ab ($Q_{\text{sync},i} \neq Q_{\text{async},i}$), färbt sich das betroffene `RIPPLE FFi` **rot** statt amber.
  * Das Statusfeld unten im Block (`idle` / `TOGGLED`) markiert in **cyan**, welches Flip-Flop in Bank B zuletzt umgeschaltet hat (`last_ff_ce`).

---

## 5. Quadrant 2 (Oben rechts): Steuerung, Dual-Readout & Hardware-Glitch-Trace

Rechts oben in der Kartenkopfzeile sitzt die **`CLK 0` / `CLK 1`-Anzeige**. Sie spiegelt `clk_vis` wider (ein hardwareseitiger Pulse-Stretcher verlängert selbst einen $10\text{ ns}$-Single-Step auf $80\text{ ms}$, damit jeder Impuls optisch erkennbar bleibt).

### 5.1 Dual-Readout (Bank A vs. Bank B)
* **SYNCHRON (Bank A):** Zeigt den aktuellen Zählerstand als Hex (`0x0..0xF`), Dezimal (`0..15`) und über vier Bit-LEDs ($Q_3, Q_2, Q_1, Q_0$ von links nach rechts).
  * **`RCO`-Tag (Ripple Carry Out):** Leuchtet grün bei Vollausschlag in Zählrichtung (`1111` bei `UP`, `0000` bei `DOWN`).
  * **`J=K` / `Next`:** Zeigt das aktuelle 4-Bit-Toggle-Muster an den Eingängen sowie den vorausberechneten Folgewert (`sync_next`).
* **ASYNCHRON / RIPPLE (Bank B):** Identisches Anzeigeformat in Amber.
  * **`BUSY`-Tag:** Leuchtet amber während laufender Ripple-Kette.
  * **Bit-Mismatch-Rahmen:** Jede Bit-LED, die momentan von Bank A abweicht, erhält eine rote Umrandung; gleichzeitig leuchtet der gesamte Kasten von Bank B rot auf.
  * **`Carry-Delay` / `Last FF`:** Zeigt die 3-Bit-Maske `tpd_pending` (Bit 2 = `tpd3`, Bit 1 = `tpd2`, Bit 0 = `tpd1`) und den Namen des zuletzt umgeschalteten Flip-Flops.
* Im Einzelbank-Modus (`SYNC` oder `ASYNC`) wird die jeweils inaktive Bank optisch abgedimmt.

### 5.2 Betriebsart, Richtung und Ripple-Verzögerung ($t_{\text{pd}}$)
* **Modus (`SYNC` / `ASYNC` / `COMPARE`):** Schaltet das Takt-Enable gezielt nur auf Bank A, nur auf Bank B oder im Lockstep auf beide Bänke.
* **Richtung (`UP ↑` / `DOWN ↓`):** Kehrt sowohl die synchrone Carry-Logik (Wechsel zwischen $Q_i$ und $\bar{Q}_i$) als auch die Flankenbedingung der Ripple-Stufen sofort um.
* **Ripple $t_{\text{pd}}$ / Stufe (`REG_CTRL[11:9]`):**

| Auswahlwert | Verzögerung @ $100\text{ MHz}$ | Takte / Stufe | Typischer Einsatz |
|---|---|---|---|
| `0` | $10\text{ ns}$ | $1$ | Reale Hochgeschwindigkeits-Kaskade; Auswertung über `REG_RIPPLE_TRACE` und Burst-Waveform |
| `1` | $100\text{ ns}$ | $10$ | Kurze Hardware-Laufzeit (z. B. für Logic-Analyzer-Vergleiche) |
| `2` | $10\text{ ms}$ | $1{,}000{,}000$ | Kurzer, im Browser gerade noch sichtbarer Glitch-Impuls |
| `3` | $50\text{ ms}$ | $5{,}000{,}000$ | Flüssige Kaskade bei $1\text{ Hz}$ oder $2\text{ Hz}$ Auto-Takt |
| `4` *(Default)* | $150\text{ ms}$ | $15{,}000{,}000$ | Ideale Demo-Geschwindigkeit: `0111 -> 0110 -> 0100 -> 0000 -> 1000` klar verfolgbar |
| `5` | $300\text{ ms}$ | $30{,}000{,}000$ | Zeitlupe für detaillierte Analyse |
| `6` | $500\text{ ms}$ | $50{,}000{,}000$ | Super-Zeitlupe und gezielte Overrun-Demo ab $1\text{ Hz}$ Auto-Takt |
| `7` | **Manual Sub-Step** | Manuell | Die Ripple-Kette hält vor jeder Verzögerungsstufe an und wartet auf `↳ Sub-Step` |

### 5.3 Takt-, Einzelschritt- und Sprung-Steuerung
* **`▶ Auto` / `⏸ Pause` & Frequenz (`0.5 / 1 / 2 / 5 Hz`):** Startet bzw. stoppt den internen Hardware-Taktteiler (`REG_DIV_INFO`).
* **`⏭ Step`:** Löst genau einen 1-Takt-Impuls (`pulse_step`) aus.
* **`↳ Sub-Step`:** Aktiviert im Modus `Manual Sub-Step` (`tpd_sel = 7`) exakt die nächste wartende Ripple-Stufe; die Schaltfläche hebt sich gelb hervor, solange ein Sub-Step ansteht.
* **`CLK LOW` / `CLK HIGH`:** Manueller Taktpegel mit hardwareseitiger Flankenerkennung (steigende Flanke `LOW -> HIGH` zählt weiter).
* **`Reset`:** Führt ein Soft-Reset beider Zählerbänke, der Ripple-Pipeline und aller Zähler aus und pausiert den Auto-Takt.
* **Worst-Case-Sprünge (`0111->1000 (UP)`, `1000->0111 (DN)`, `1111->0000 (UP)`):** Pausieren den Auto-Takt, stellen `COMPARE` sowie die passende Richtung ein und laden den Startwert über die `preset`/`clear`-Eingänge aller acht `jk_flipflop_core`-Instanzen. Ein anschließender Klick auf **`⏭ Step`** triggert sofort die maximale 4-Stufen-Kaskade.
* **`Preset F` / `Clear 0`:** Setzt beide Bänke asynchron auf `1111` bzw. `0000` und bricht laufende Ripple-Ketten ab.

### 5.4 Hardware-Ripple-Trace (`REG_RIPPLE_TRACE`) und Telemetrie-Zähler
Selbst bei $t_{\text{pd}} = 10\text{ ns}$ (viel schneller als jedes HTTP-Polling) protokolliert die FPGA-Logik jede einzelne Zwischenstufe des letzten Übergangs direkt in Hardware:

* **Blauer Chip (links):** Ausgangszustand vor der Taktflanke (`trace_start`).
* **Rote Chips mit Blitz (`⚡`):** Transiente, fehlerhafte Zwischenzustände während der Ripple-Ausbreitung.
* **Grüner Chip (rechts):** Stabiler Endzustand (`trace_final`).
* **Beispiel `0111 -> 1000`:** `0111 (7)` -> `0110 (6) ⚡` -> `0100 (4) ⚡` -> `0000 (0) ⚡` -> `1000 (8)`.
* **Zählerzeile:**
  * `CLK`: Gesamtzahl ausgeführter Haupt-Taktflanken (`REG_CLK_CNT`).
  * `Glitches`: Gesamtzahl der im Ripple-Zähler aufgetretenen transienten Zwischenzustände (`REG_GLITCH_CNT`). Bei `0111 -> 1000` steigt dieser Zähler exakt um `3`.
  * `Overruns`: Anzahl verlorener Carries durch zu schnelle Taktung (`REG_OVERRUN_CNT`).
  * `Clr Cnt`: Setzt nur die drei Telemetrie-Zähler und das `overrun_flag` zurück, ohne den Zählerstand zu verändern.

---

## 6. Quadrant 3 (Unten links): 10-Kanal-Waveform-Vergleich

Das HiDPI-Canvas-Oszilloskop passt sich über einen `ResizeObserver` automatisch an jede Fenstergröße an und zeichnet 220 Samples über **10 synchronisierte Digitalkanäle**:

1. **`CLK` (Cyan):** Visualisierter Haupttakt; jede steigende Flanke zeichnet zusätzlich eine vertikale Hilfslinie über alle Kanäle.
2. **`SYNC Q0` bis `SYNC Q3` (Grün):** Die vier Ausgangsbits des Synchronzählers. Bei `0111 -> 1000` fallen `Q0..Q2` und steigt `Q3` exakt auf derselben vertikalen Linie.
3. **`ASYN Q0` bis `ASYN Q3` (Amber):** Die vier Ausgangsbits des Ripple-Zählers. Hier bildet sich die charakteristische, um jeweils $t_{\text{pd}}$ versetzte Treppe ab.
4. **`GLITCH` (Rot):** High-Pegel und durchgängig rot/amber hinterlegtes vertikales Band, solange `mismatch` oder `ripple_busy` aktiv ist.

### Besondere Waveform-Funktionen
* **Smart Auto-Freeze (`LIVE` / `AUTO-FREEZE` / `HOLD`):** Oben rechts im Canvas zeigt ein kleines Badge den Aufzeichnungsstatus. Während `Auto` läuft oder ein `Step` / eine Ripple-Kette aktiv ist, scrollt die Kurve im `LIVE`-Modus. Nach dem Abklingen eines Einzelschritts zeichnet das Dashboard noch eine kurze Nachlaufphase (24 Samples) und wechselt dann automatisch in **`AUTO-FREEZE`**. So bleibt ein gerade aufgenommener `0111 -> 1000`-Übergang dauerhaft im Bild stehen, statt bei ruhendem Takt links herauszuscrollen.
* **`⏸ Hold` / `▶ Resume`:** Friert die Aufzeichnung auch bei laufendem Auto-Takt manuell ein.
* **`Clear`:** Löscht den Sample-Puffer und startet sofort sauber mit dem aktuellen Hardware-Zustand.
* **Sub-Cycle-Burst-Einblendung bei $10\text{ ns}$ / $100\text{ ns}$:** Steht $t_{\text{pd}}$ auf Stufe `0` oder `1`, ist die reale Ripple-Kette nach $30\text{ ns}$ bzw. $300\text{ ns}$ bereits abgeschlossen, bevor der nächste 40-ms-HTTP-Poll eintrifft. Erkennt das Frontend über `event_seq` einen neuen Übergang mit `trace.hop_count > 1`, speist es die vom FPGA in `REG_RIPPLE_TRACE` aufgezeichneten Hops als zeitlich gedehnten Burst direkt in die Waveform ein. Dadurch bleiben auch Nanosekunden-Glitches visuell auswertbar.

---

## 7. Quadrant 4 (Unten rechts): 16-Zustands-Tabelle & Yosys-Schematics

Über die zwei Tabs im Kartenkopf lässt sich zwischen zwei Referenzansichten umschalten:

### Tab 1: 16-Zustands-Tabelle (Klick = Load)
Listet alle 16 möglichen 4-Bit-Zustände (`0..15`) mit folgenden Spalten auf:
* `DEC`, `HEX`, `Q3..Q0`: Binär- und Zahlenwert.
* `Sync J=K`: Welche Flip-Flops im Synchronzähler beim nächsten Takt ein $J{=}K{=}1$ sehen.
* `Hops (UP/DOWN)`: Wie viele Flip-Flops in Serie kippen (Worst-Case-Zeilen mit **4 FF** sind rot hervorgehoben).
* `Ripple-Übergang (UP/DOWN)`: Komplette theoretische Sequenz aller Zwischenzustände.

Die Spalten passen sich beim Umschalten zwischen `UP` und `DOWN` automatisch an. Die jeweils aktuellen Positionen von Bank A (**grün**), Bank B (**amber**) oder beiden gemeinsam (**grün-amber Verlauf**) werden live markiert. **Ein Klick auf eine beliebige Zeile** sendet sofort `POST /api/load` und setzt beide Zählerbänke direkt auf diesen Zustand.

### Tab 2: Yosys-Schematics (SVG)
Bindet die per Yosys und `netlistsvg` aus dem echten Verilog-RTL generierten Schaltpläne direkt ein:
* `jk_counter_sync_rtl.svg` – Hierarchische RTL-Struktur des 4-Bit-Synchronzählers (`u_ff0..u_ff3`).
* `jk_counter_async_rtl.svg` – Hierarchische RTL-Struktur des Ripple-Zählers inkl. Verzögerungs- und Trace-Logik.
* `jk_counter_sync_xilinx.svg` – Gemappte Xilinx-7-Series-Primitive (LUTs und Flip-Flops für den Zynq-7020).
* `axi_jk_counter_rtl.svg` – Gesamter AXI4-Lite-Top-Wrapper.

Über **`Vollbild ↗`** öffnet sich das ausgewählte SVG zum freien Zoomen in einem eigenen Browser-Tab.

---

## 8. Datenfluss: AXI4-Lite-Register & REST-API

Der Python-Server (`sw/jk_counter_web.py`) mappt die $4\text{ KiB}$-AXI4-Lite-Region bei `0x43C00000` über `/dev/mem` + `mmap` und stellt eine thread-sichere REST-API bereit:

| HTTP-Endpunkt | Beschreibung |
|---|---|
| `GET /api/status` | Liest alle 10 Hardware-Register atomar (unter Lock) und liefert das vollständige JSON-Objekt für UI & Waveform (Poll-Intervall: $40\text{ ms}$). |
| `POST /api/ctrl` | Aktualisiert `REG_CTRL` (Modus, Richtung, Frequenz, $t_{\text{pd}}$, `enable`, `manual_clk`) und feuert Write-1-Pulse-Strobes (`step`, `sub_step`, `soft_reset`, `clear_cnt`). |
| `POST /api/load` | Schreibt `REG_LOAD` für paralleles Laden (`load_val` + `load_pulse`), `preset_all` oder `clear_all`. |
| `GET /api/schematics` / `/schematics/<svg>` | Listet und liefert die generierten Yosys-SVG-Dateien aus. |

### Zuordnung der Hardware-Register (`0x43C00000`)

| Offset | Register | Zugriff | Kerninhalt für das Dashboard |
|---|---|---|---|
| `0x00` | `REG_CTRL` | R/W | `enable`, `speed_sel`, `step`, `soft_reset`, `clear_cnt`, `mode_sel`, `dir`, `tpd_sel`, `sub_step`, `manual_clk` |
| `0x04` | `REG_LOAD` | R/W | `load_val[3:0]`, `load_pulse`, `preset_all`, `clear_all` |
| `0x08` | `REG_STATUS` | R | `q_sync`, `q_async`, `q_out`, `clk_vis`, `ripple_busy`, `mismatch`, `overrun_flag`, `tpd_pending`, `sync_rco`, `event_seq` |
| `0x0C` | `REG_JK_STATE` | R | `sync_jk`, `sync_qn`, `async_qn`, `last_ff_ce`, `sync_next` |
| `0x10` | `REG_RIPPLE_TRACE` | R | `hop0..hop3`, `hop_count`, `start_val`, `final_val`, `had_glitch` |
| `0x14` | `REG_CLK_CNT` | R | 32-Bit-Taktflankenzähler |
| `0x18` | `REG_GLITCH_CNT` | R | 32-Bit-Zähler transienter Ripple-Zwischenzustände |
| `0x1C` | `REG_OVERRUN_CNT` | R | 32-Bit-Zähler für Ripple-Überläufe |
| `0x20` | `REG_DIV_INFO` | R | Aktueller 28-Bit-Stand des Auto-Taktteilers |
| `0x24` | `REG_VERSION` | R | Hardware-ID `0x16010001` |

---

## 9. Empfohlene Praxis-Experimente am Dashboard

### Experiment 1: Worst-Case-Glitch `0111 -> 1000` in Zeitlupe
1. `Ripple t_pd` auf **`150 ms (Demo Default)`** stellen.
2. **`0111->1000 (UP)`** klicken (lädt `0x7` in beide Bänke).
3. Einmal **`⏭ Step`** klicken.
4. **Beobachtung:** Bank A schaltet sofort auf `1000`. Bank B wandert über $3 \cdot 150\text{ ms} = 450\text{ ms}$ durch `0110 -> 0100 -> 0000 -> 1000`. Im Waveform-Fenster bildet sich die charakteristische Treppe samt rotem `GLITCH`-Band und friert danach automatisch im `AUTO-FREEZE` ein.

### Experiment 2: Einzelstufen-Inspektion (`Manual Sub-Step`)
1. `Ripple t_pd` auf **`Manual Sub-Step`** stellen.
2. **`0111->1000 (UP)`** und dann **`⏭ Step`** klicken – Bank B stoppt bei `0110` (`tpd1` leuchtet rot).
3. Dreimal nacheinander **`↳ Sub-Step`** klicken, um jeden Zwischenzustand (`0100`, `0000`, `1000`) beliebig lange in Schaltplan, Readout und Tabelle zu inspizieren.

### Experiment 3: Echtzeit-Ripple ($10\text{ ns}$) und Hardware-Trace
1. `Ripple t_pd` auf **`10 ns (1 clk)`** stellen.
2. **`0111->1000 (UP)`** -> **`⏭ Step`**.
3. **Beobachtung:** Obwohl die gesamte Kaskade in $30\text{ ns}$ abläuft, liefert `REG_RIPPLE_TRACE` exakt `0111 (7) -> 0110 (6) ⚡ -> 0100 (4) ⚡ -> 0000 (0) ⚡ -> 1000 (8)`, der Glitch-Zähler steigt um `3`, und die Waveform blendet die Hops als gedehnten Burst ein.

### Experiment 4: $f_{\max}$-Limit von Ripple-Zählern (Overrun provozieren)
1. `Ripple t_pd` auf **`500 ms (Overrun-Demo)`** und Auto-Frequenz auf **`2 Hz`** oder **`5 Hz`** stellen.
2. **`▶ Auto`** starten.
3. **Beobachtung:** Da die Taktperiode ($T_{\text{clk}} = 500\text{ ms}$ bzw. $200\text{ ms}$) kürzer ist als die maximale Ausbreitungszeit $3 \cdot t_{\text{pd}} = 1500\text{ ms}$, überholt der nächste Takt die laufende Kette. Die Pill **`OVERRUN`** leuchtet rot auf, `REG_OVERRUN_CNT` zählt hoch und Bank B läuft dauerhaft gegen Bank A auseinander.

### Experiment 5: Rückwärtszählen (`DOWN`)
1. **`1000->0111 (DN)`** klicken und **`⏭ Step`** auslösen.
2. **Beobachtung:** Im `DOWN`-Betrieb kippt die nächste Stufe beim Übergang $0 \to 1$. Die Ripple-Kaskade läuft daher über `1000 -> 1001 -> 1011 -> 1111 -> 0111` (ebenfalls 3 transiente Glitches).

---

## 10. Betriebs- und Diagnosehinweise

* **Manueller Taktpegel (`CLK HIGH`):** Solange die Schaltfläche auf **`CLK HIGH`** steht, bleibt `clk_vis` dauerhaft auf `1` und verdeckt in der Waveform die Impulse von `⏭ Step` und `▶ Auto`. Für reguläre Messungen sollte der Button auf **`CLK LOW`** stehen.
* **Browser-Cache nach UI-Updates:** Nach Änderungen an `app.js` oder `style.css` die Seite einmal mit `Strg+F5` neu laden.
* **Verifizierte FPGA-Eckdaten (Vivado 2026.2 @ $100\text{ MHz}$):**
  * Timing: $WNS = +2{,}339\text{ ns}$, $WHS = +0{,}093\text{ ns}$, $0$ Failing Endpoints.
  * Ressourcenverbrauch: `831` Slice LUTs ($1{,}56\%$), `827` Slice Registers ($0{,}78\%$), `0` BRAMs.