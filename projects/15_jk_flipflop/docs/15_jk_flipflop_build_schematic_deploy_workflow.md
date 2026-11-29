# Build-, Schematic- & Deploy-Workflow (`scripts/`) — Detaillierte Analyse

## 1. Übersicht der Toolchain

Das Projekt verzichtet bewusst auf manuelle Klick-Schritte in der Vivado-GUI. Der gesamte Lebenszyklus — von der RTL-Simulation über die Schaltplan-Generierung und den Hardware-Bitstream bis zum Live-Deployment auf dem Zynq-7020 — ist in fünf modularen Skripten unter `scripts/` automatisiert.

| Komponente | Umgebung | Werkzeug / Pfad |
| :--- | :--- | :--- |
| **RTL-Simulation** | WSL2 (Ubuntu 24.04) | Icarus Verilog (`iverilog`, `vvp`), GTKWave |
| **Schematics (SVG)** | WSL2 (Ubuntu 24.04) | Yosys, `netlistsvg`, Perl (weißer SVG-Hintergrund) |
| **UI-Check & Bundling** | WSL2 (Ubuntu 24.04) | Node.js (`node --check`), Python 3 (`bundle_ui.py`) |
| **C-Cross-Compile** | WSL2 (Ubuntu 24.04) | `arm-linux-gnueabihf-gcc -O2 -Wall -Wextra -static` |
| **Synthese & Bitstream** | Windows 11 (via `cmd.exe /c`) | Vivado 2026.2 (`D:\AMDDesignTools\2026.2\Vivado\bin\vivado.bat`) |
| **Bitstream-Konvertierung** | Windows 11 (via `cmd.exe /c`) | Bootgen 2026.2 (`bootgen.bat -arch zynq -process_bitstream bin`) |
| **Zielsystem** | MYD-C7Z020-V2 (`192.168.50.2`) | PetaLinux (BusyBox), Linux FPGA Manager, Python 3 |

## 2. Schritt-für-Schritt-Workflow

### Schritt 1 — RTL-Simulation (`./scripts/sim.sh`)

~~~bash
./scripts/sim.sh
~~~

Kompiliert `rtl/jk_flipflop_core.v`, `rtl/axi_jk_flipflop.v` und `tb/tb_jk_flipflop.v` mit strengen Warnungen (`-g2012 -Wall`) nach `out/tb_jk_flipflop.vvp` und führt die 28 Selbsttests aus. Erzeugt zudem `out/jk_flipflop.vcd`.

### Schritt 2 — Schematics generieren (`./scripts/gen_schematics.sh`)

~~~bash
./scripts/gen_schematics.sh
~~~

Erzeugt drei GitHub-taugliche SVG-Schaltpläne unter `docs/schematics/`:
1. **`jk_flipflop_core_rtl.svg`** (150 KB): Generische RTL-Gatterdarstellung des Flip-Flop-Kerns (`proc; opt; clean`).
2. **`jk_flipflop_core_xilinx.svg`** (138 KB): Technologie-Mapping auf echte 7-Series-Primitives (`synth_xilinx -family xc7`, bereinigt durch `hierarchy -purge_lib` gegen leere Submodule).
3. **`axi_jk_flipflop_rtl.svg`** (246 KB): Vollständige Darstellung des AXI4-Lite-Wrappers inklusive Taktteiler und Zähler.

**Warum der Perl-Nachbearbeitungsschritt (`add_white_bg`)?**
`netlistsvg` exportiert SVGs standardmäßig mit transparentem Hintergrund und schwarzen Linien. Im GitHub-Dark-Mode wären diese Schaltpläne sonst kaum lesbar. Durch das Einfügen von `<rect id="svg-bg" width="100%" height="100%" fill="#ffffff"/>` direkt nach dem `<svg>`-Tag bleiben sie in jedem Theme kontrastreich.

### Schritt 3 — Software- & UI-Build (`./scripts/build.sh --sw-only`)

~~~bash
./scripts/build.sh --sw-only
~~~

Führt nur die schnellen Software-Schritte aus:
1. Syntaktische Vorabprüfung von `sw/web_ui/dashboard.js.in` mit `node --check` (fängt JS-Tippfehler vor dem Deployment ab).
2. `scripts/bundle_ui.py` kopiert die drei UI-Dateien nach `out/ui_assets/` und generiert zeitgleich `out/web_ui_bundle.h`.
3. Cross-Compilation des statischen ARMv7 C-Servers (`out/jk_ff_web`).

### Schritt 4 — Vollständiger Hardware- + Software-Build (`./scripts/build.sh`)

~~~bash
./scripts/build.sh
~~~

Erweitert Schritt 3 um die vollständige FPGA-Toolkette:
1. Kopiert `rtl/*.v` und `vivado/*.tcl` in das native Windows-Build-Verzeichnis `/mnt/d/vivado_builds/15_jk_flipflop` (`D:\vivado_builds\15_jk_flipflop`).
2. Erstellt lokale `.bat`-Wrapper (`run_vivado.bat`, `run_bootgen.bat`) sowie `jk_flipflop.bif` und ruft sie über `cmd.exe /c` auf.
3. Vivado (`vivado/build.tcl`) legt das Projekt neu an, wendet `myir_ps7_preset.tcl` auf `ps7` an, verknüpft `axi_jk_flipflop_0` an `M_AXI_GP0` auf `0x43C00000` ($4\text{ KB}$, $100\text{ MHz}$), führt Synthese, Place & Route sowie Bitstream-Erzeugung durch und exportiert `system_wrapper.bit`, `system.xsa`, `timing_summary.rpt` und `utilization.rpt`.
4. Bootgen wandelt `system_wrapper.bit` in das vom Linux FPGA Manager benötigte byte-geswappte Raw-Format `jk_flipflop.bit.bin` (3,9 MB) um.
5. Alle erzeugten Artefakte und Reports werden zurück nach `~/FPGA/myd_c7z020_v2/15_jk_flipflop/out/` kopiert.

### Schritt 5 — Deployment & Verifikation (`./scripts/deploy.sh`)

~~~bash
./scripts/deploy.sh              # Bitstream laden + Python-Server starten (Standard)
./scripts/deploy.sh --no-fpga    # Nur Python-Server & UI-Assets aktualisieren
./scripts/deploy.sh --c          # Optional: statischen ARMv7 C-Server starten
~~~

Das Skript stoppt zunächst laufende Webserver auf Port `8080`, kopiert bei Bedarf `jk_flipflop.bit.bin` nach `/lib/firmware/` und lädt ihn über `/sys/class/fpga_manager/fpga0/firmware`. Anschließend überträgt es `jk_ff_web.py` samt `ui_assets/` nach `/root/15_jk_flipflop/`, startet den Server im Hintergrund und prüft abschließend sowohl `/var/log/jk_ff_web.log` als auch `curl -s http://192.168.50.2:8080/api/status`.

## 3. Wichtige Stolpersteine & Lösungen (Lessons Learned)

Während der Inbetriebnahme auf WSL2, Vivado 2026.2 und PetaLinux haben sich fünf konkrete Besonderheiten gezeigt, die fest in den Skripten berücksichtigt sind:

1. **Windows-Batch-Aufruf über `cmd.exe /c` aus nativem NTFS-Verzeichnis:**
   Vivado und Bootgen werden grundsätzlich aus `/mnt/d/vivado_builds/15_jk_flipflop` per `cmd.exe /c run_vivado.bat` gestartet. Direkte Aufrufe auf `\\wsl$\...`-Pfade führen unter Windows regelmäßig zu UNC-Pfad- oder Performance-Problemen.
2. **PS7-Instanzname `ps7` in `vivado/build.tcl`:**
   Das Board-Preset `vivado/myir_ps7_preset.tcl` konfiguriert den Zynq-Prozessor explizit über `get_bd_cells ps7`. Heißt die Zelle im Block-Design `processing_system7_0`, schlägt das Preset sofort fehl. Die Instanz muss daher zwingend `ps7` heißen.
3. **Zynq-7000 BIF-Syntax ohne `[destination_device = pl]`:**
   Das Attribut `[destination_device = pl]` gilt ausschließlich für Zynq UltraScale+ (ZynqMP). Bei `-arch zynq` bricht Bootgen 2026.2 mit einem BIF-Attributfehler ab; der Eintrag lautet korrekt einfach `out\system_wrapper.bit` innerhalb von `all: { ... }`.
4. **BusyBox-Prozessverwaltung auf PetaLinux:**
   Auf dem MYD-C7Z020-V2 stehen `pkill` und `killall` nicht zuverlässig zur Verfügung. Alte Server-Instanzen werden daher portabel über `ps | awk "/(jk_ff_web|cpu_8bit_web|counter_web)/ && !/awk/ {print \$1}"` ermittelt und per `kill` beendet.
5. **SSH-Hang beim Hintergrundstart vermeiden:**
   Verkettet man `chmod +x ... && nohup ... &` in einem einzigen SSH-Befehl, hält BusyBox `stdout` für die Subshell offen und `ssh` kehrt nicht mehr zurück. Durch das Trennen in zwei getrennte Aufrufe (`ssh "$TARGET" "chmod +x ..."` und danach `ssh -n "$TARGET" "nohup ... >/var/log/jk_ff_web.log 2>&1 </dev/null &"`) beendet sich SSH sofort und zuverlässig.