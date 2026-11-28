# JK-Flip-Flop mit AXI4-Lite & Web-Analyzer (`15_jk_flipflop`) — Allgemeine Beschreibung

## 1. Projektüberblick

Das Projekt `15_jk_flipflop` implementiert ein vollwertiges, synthetisierbares **JK-Flip-Flop** auf dem **MYIR MYD-C7Z020-V2**-Entwicklungsboard (Xilinx Zynq-7020 `xc7z020clg400-1`, Linux-Zieladresse `192.168.50.2`). Ziel des Projekts ist es, klassische sequenzielle Digitaltechnik (charakteristische JK-Gleichung, Flankentriggerung, Vorrang-`PRESET`/`CLEAR` sowie den verbotenen Zustand) als reale FPGA-Hardware über AXI4-Lite an Embedded Linux anzubinden und in einem responsiven Browser-Dashboard auf Port `8080` live steuer- und analysierbar zu machen.

Gegenüber einer reinen Software- oder Browser-Simulation bietet dieser Aufbau entscheidende Vorteile:
* **Echte PL-Hardware bei $100\text{ MHz}$:** Alle Eingangs-, Takt-, Prioritäts- und Zählfunktionen laufen als synthetisierte Logik im FPGA-Fabric des Zynq-7020.
* **Vollständige Abdeckung aller JK-Betriebsarten:** `HOLD`, `RESET`, `SET`, `TOGGLE`, sofortiges Vorrang-`PRESET`, sofortiges Vorrang-`CLEAR` sowie die gezielte Nachbildung des verbotenen Zustands ($Q = 1, \bar{Q} = 1$) mit deterministischer Auflösung beim Loslassen.
* **Drei flexible Taktquellen:** Programmierbarer Auto-Takt ($0{,}5\text{ Hz}$, $1\text{ Hz}$, $2\text{ Hz}$, $5\text{ Hz}$), präziser Single-Step (`+1 CLK Step`) und direkter `Manual CLK`-Pegel mit steigender Flankenerkennung.
* **Durchgängiger, reproduzierbarer Workflow:** Das Projekt liegt vollständig isoliert im Verzeichnis `~/FPGA/myd_c7z020_v2/15_jk_flipflop/` und kombiniert Open-Source-Verifikation (Icarus Verilog, Yosys, `netlistsvg`) mit dem skriptgesteuerten Vivado-2026.2-Batch-Build.

## 2. Systemaufbau auf dem Zynq-7020

Die Architektur gliedert sich in drei sauber getrennte Ebenen, sodass jede Schicht einzeln getestet, dokumentiert und in Folgeprojekten wiederverwendet werden kann.

~~~text
Browser (100dvh Web-Dashboard, Port 8080)
   |  HTTP GET /api/status, POST /api/ctrl, POST /api/inputs
   v
Processing System (PS7, ARM Cortex-A9, PetaLinux @ 192.168.50.2)
   |  jk_ff_web.py (Standard) oder jk_ff_web (statischer ARMv7 C-Server)
   |  /dev/mem + mmap (4 KB @ 0x43C00000)
   v
AXI Interconnect (M_AXI_GP0, 100 MHz FCLK_CLK0)
   v
Programmable Logic (PL / FPGA)
   +-- axi_jk_flipflop.v    (AXI4-Lite-Slave, Taktteiler, W1P-Pulse, Zähler)
         +-- jk_flipflop_core.v (JK-Logik, PRE/CLR-Vorrang, Vorschau)
~~~

### 2.1 Programmable Logic (PL / FPGA)

In der programmierbaren Logik läuft die gesamte Hardware streng synchron zu einer einzigen Taktdomäne (`S_AXI_ACLK` = $100\text{ MHz}$, Active-Low-Reset `S_AXI_ARESETN`):
* **`rtl/jk_flipflop_core.v`:** Der eigentliche Flip-Flop-Kern ohne Bus-Abhängigkeit. Er berechnet die charakteristische Gleichung $Q_{n+1} = (J \cdot \bar{Q}) + (\bar{K} \cdot Q)$, verarbeitet `PRESET`/`CLEAR` vorrangig, liefert eine kombinatorische Vorschau (`next_op`, `q_next_preview`) und erzeugt 1-Takt-Ereignisimpulse für die Zähler.
* **`rtl/axi_jk_flipflop.v`:** Der AXI4-Lite-Slave auf `0x43C00000` (Adressbereich $4\text{ KB}$). Er stellt die 32-Bit-Register bereit, erzeugt die Auto-Clear-Impulse (`step`, `soft_reset`, `clear_cnt`), teilt den $100\text{ MHz}$-Takt für den Auto-Betrieb und zählt Taktflanken (`clk_cnt`), echte Zustandswechsel (`toggle_cnt`) sowie Ereignissequenzen (`event_seq`).

### 2.2 Processing System (PS / Embedded Linux)

Auf dem ARM-Cortex-A9-Prozessor des Zynq-7020 läuft PetaLinux. Über `/sys/class/fpga_manager/fpga0/firmware` wird der konvertierte Bitstream (`/lib/firmware/jk_flipflop.bit.bin`) zur Laufzeit ohne Neustart in den FPGA geladen. Anschließend greift der Webserver direkt über `/dev/mem` und `mmap` auf die physische Basisadresse `0x43C00000` zu:
* **Standard-Backend (`sw/jk_ff_web.py`):** Multithreaded Python-HTTP-Server (`ThreadingHTTPServer`), liefert die UI-Assets aus `ui_assets/` aus und erlaubt UI-Änderungen innerhalb weniger Sekunden ohne Cross-Compilation.
* **Optionales C-Backend (`sw/jk_ff_web.c`):** Statisch gelinktes ARMv7-Binary (`out/jk_ff_web`), in dem HTML, CSS und JavaScript direkt als Byte-Arrays (`out/web_ui_bundle.h`) eingebettet sind.

### 2.3 Visualisierung & Analyse (Web-Dashboard)

Der Browser stellt eine vollständig dynamische `100dvh`-Oberfläche ohne Scrollbalken dar. Sie vereint vier synchronisierte Ansichten:
1. **Animiertes JK-Schaltbild (SVG)** mit farbigen Signalleitungen, Rückkopplungspfaden ($Q \to K$, $\bar{Q} \to J$) und rotem Flanken-Flash.
2. **Steuerung & Ausgangszustand** mit Direkt-Tastern (`J`, `K`, `PRESET`, `CLEAR`), großen $Q$/$\bar{Q}$-Statuskarten und Live-Zählern.
3. **Interaktive Live-Wahrheitstabelle**, die sowohl den nächsten erwarteten Übergang als auch die zuletzt ausgeführte Operation markiert und per Zeilenklick die Eingänge direkt im FPGA setzt.
4. **Digital-Waveform (`ResizeObserver`-SVG)** für alle sieben Signale (`CLK`, `J`, `K`, `PRE`, `CLR`, `Q`, `/Q`) mit Hold-Freeze.

## 3. Warum diese Architektur gewählt wurde

* **Trennung von Kern und Bus-Wrapper:** Würde die JK-Logik direkt im AXI-Slave vermischt liegen, wären sowohl die Yosys/`netlistsvg`-Schematics unübersichtlich als auch eine spätere Wiederverwendung (z. B. vier verkettete JK-Flip-Flops für einen Synchron-/Asynchronzähler) unnötig aufwendig.
* **Single-Clock-Prinzip statt Gated Clock:** Heruntergeteilte Takte auf regulären FPGA-Routing-Leitungen verursachen Clock-Skew und Timing-Probleme. Die Nutzung eines 1-Takt-Clock-Enables (`clk_ce`) garantiert deterministisches Timing und große Frequenzreserven.
* **Hardware-Versionsregister (`0x18`):** Der feste Wert `0x15010001` dient beim Serverstart und im Dashboard-Badge als sofortiger Sanity-Check, ob der korrekte Bitstream geladen und `M_AXI_GP0` fehlerfrei erreichbar ist.

## 4. Verifizierte Hardware-Benchmarks (`xc7z020clg400-1`, Vivado 2026.2)

| Kennzahl | Messwert | Bewertung / Reserve |
| :--- | :--- | :--- |
| **Systemtakt (`clk_fpga_0`)** | $100{,}0\text{ MHz}$ ($T = 10{,}0\text{ ns}$) | Single-Clock-Design, keine Gated Clocks |
| **Worst Negative Slack (WNS)** | $+3{,}801\text{ ns}$ | $f_{\max} \approx 161{,}3\text{ MHz}$ |
| **Total Negative Slack (TNS)** | $0{,}000\text{ ns}$ | $0 / 1483$ Failing Endpoints |
| **Worst Hold Slack (WHS)** | $+0{,}056\text{ ns}$ | $0 / 1483$ Hold-Verletzungen |
| **Worst Pulse Width Slack (WPWS)** | $+4{,}020\text{ ns}$ | $0 / 701$ Pulse-Width-Verletzungen |
| **Slice LUTs (inkl. AXI-Interconnect)** | $537 / 53\,200$ | $1{,}01\,\%$ Auslastung |
| **Slice Registers (inkl. AXI-Interconnect)** | $636 / 106\,400$ | $0{,}60\,\%$ Auslastung |
| **Block RAM Tiles** | $0 / 140$ | $0{,}00\,\%$ (rein registerbasiert) |
| **Icarus-Verilog-Testbench** | $28 / 28$ Checks | $0$ Fehler, $0$ Warnungen |

## 5. Verzeichnisstruktur

~~~text
~/FPGA/myd_c7z020_v2/15_jk_flipflop/
├── rtl/
│   ├── jk_flipflop_core.v          # Reiner JK-Flip-Flop-Kern
│   └── axi_jk_flipflop.v           # AXI4-Lite-Wrapper, Taktteiler, Zähler
├── tb/
│   └── tb_jk_flipflop.v            # Icarus-Testbench (28 AXI4-Lite-Checks)
├── vivado/
│   ├── build.tcl                   # Batch-Build für Vivado 2026.2
│   └── myir_ps7_preset.tcl         # PS7-Konfiguration für MYD-C7Z020-V2
├── sw/
│   ├── jk_ff_web.py                # Python-Webserver (Standard, Port 8080)
│   ├── jk_ff_web.c                 # Statischer ARMv7 C-Webserver (optional)
│   └── web_ui/                     # index.html.in, style.css.in, dashboard.js.in
├── scripts/
│   ├── sim.sh                      # Icarus-Simulation
│   ├── gen_schematics.sh           # Yosys + netlistsvg (3 SVGs)
│   ├── bundle_ui.py                # Erzeugt ui_assets/ & web_ui_bundle.h
│   ├── build.sh                    # UI-Check, Cross-Compile, Vivado, Bootgen
│   └── deploy.sh                   # FPGA-Manager-Load & Server-Deployment
├── docs/
│   └── schematics/                 # jk_flipflop_core_rtl/xilinx.svg, axi_jk_flipflop_rtl.svg
└── out/                            # jk_flipflop.bit.bin, system.xsa, Reports, Binary
~~~