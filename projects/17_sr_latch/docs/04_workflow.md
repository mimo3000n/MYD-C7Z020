# 17_sr_latch — Build-, Test-, Deploy- & Git-Workflow

## Entwicklungsumgebung und Pfade

| Bereich | Pfad / Adresse | Hinweis |
| :--- | :--- | :--- |
| **WSL2-Projektroot** | `~/FPGA/myd_c7z020_v2/17_sr_latch` | Hauptarbeitsverzeichnis (Ubuntu 24.04) |
| **Windows-Vivado-Build** | `/mnt/d/vivado_builds/17_sr_latch` (`D:\vivado_builds\17_sr_latch`) | Vermeidet langsame WSL-Dateisystem-I/O bei Vivado |
| **Vivado & Bootgen** | `D:\AMDDesignTools\2026.2\Vivado\bin\{vivado,bootgen}.bat` | Aus WSL2 immer via `cmd.exe /c` aufrufen |
| **Git-Repo (`grepo`)** | `/home/mimo3000n/git/MYD-C7Z020` (`projects/17_sr_latch/`) | Sparse Checkout, Branch `main` |
| **Target-Board** | `root@192.168.50.2` (SSH/SCP passwortlos) | Remote-Dir `/root/17_sr_latch`, Firmware `/lib/firmware/sr_latch.bit.bin`, Log `/var/log/sr_latch_web.log` |

## 5-Stufen-Workflow

### 1. RTL-Simulation (`./scripts/sim.sh`)

Kompiliert beide RTL-Module und die AXI4-Lite-Testbench mit strikten Warnungen (`iverilog -Wall -g2012`) und führt alle 33 Prüfpunkte aus:

~~~bash
cd ~/FPGA/myd_c7z020_v2/17_sr_latch
./scripts/sim.sh
~~~

- **Erwartetes Ergebnis:** `TB SUMMARY: 33 PASSED, 0 FAILED`, VCD unter `build/tb_sr_latch.vcd`.

### 2. Schaltplan-Erzeugung (`./scripts/gen_schematics.sh`)

Erstellt drei Vektor-Schaltpläne unter `docs/schematics/` mittels Yosys und `netlistsvg`:

~~~bash
./scripts/gen_schematics.sh
~~~

- `docs/schematics/sr_latch_core_rtl.svg` (RTL-Ebene, ~282 KB)
- `build/sr_latch_core_xilinx.svg` (nicht im Git) (7-Series Technologie-Mapping via `synth_xilinx -family xc7`, ~3,2 MB)
- `docs/schematics/axi_sr_latch_rtl.svg` (Top-Level inkl. AXI4-Lite, ~178 KB)
- **Wichtiger Fix:** Nach `synth_xilinx` enthält die JSON-Datei ungenutzte Xilinx-Blackbox-Module (`PS7`, `PS8`, `IOBUF*` mit `inout`-Ports), an denen `netlistsvg` scheitert. Das Skript filtert `build/sr_latch_core_xilinx.json` per Python-Einzeiler vor `netlistsvg` exakt auf `d["modules"] = {"sr_latch_core": ...}`.

### 3. Vivado 2026.2 Batch-Build & Bootgen (`./scripts/build.sh`)

~~~bash
./scripts/build.sh            # Vollständiger FPGA- + Bootgen-Build
./scripts/build.sh --sw-only  # Schneller Durchlauf ohne Vivado/Bootgen
~~~

Ablauf im Voll-Build:
1. Synchronisiert `rtl/*.v` und `vivado/{build.tcl,myir_ps7_preset.tcl,sr_latch.bif}` nach `/mnt/d/vivado_builds/17_sr_latch`.
2. Startet `vivado.bat -mode batch -source vivado\build.tcl` über `cmd.exe /c` (Block-Design mit `ps7` @ 100 MHz `FCLK_CLK0`, `M_AXI_GP0`, `axi_sr_latch_0` an `0x43C00000`, `proc_sys_reset`, `axi_interconnect`).
3. Erzeugt `system_wrapper.bit.bin` über `bootgen.bat -image vivado\sr_latch.bif -arch zynq -process_bitstream bin -w on`.
4. Kopiert `build/sr_latch.bit.bin`, `build/timing_summary.rpt` und `build/utilization.rpt` zurück nach WSL2 und gibt WNS/LUT/FF-Auszüge aus.

### 4. Live-Deployment auf `192.168.50.2` (`./scripts/deploy.sh`)

~~~bash
./scripts/deploy.sh           # Bitstream + SW/UI deployen & Server starten
./scripts/deploy.sh --no-fpga # Nur Python-Backend & UI aktualisieren
~~~

Ablauf:
1. Beendet laufende `sr_latch_web.py`-Prozesse **vor** dem FPGA-Load (verhindert AXI-Bus-Freeze durch Browser-Polling auf `0x43C00000` während `fpga_manager` schreibt).
2. Überträgt (ohne `--no-fpga`) `build/sr_latch.bit.bin` nach `/lib/firmware/sr_latch.bit.bin` und programmiert den FPGA über `/sys/class/fpga_manager/fpga0/{flags,firmware}`.
2. Kopiert `common/py/{fpga_common.py,web_base.py}` nach `/root/17_sr_latch/common_py/` sowie `sw/sr_latch_web.py` und `sw/web_ui/{index.html,style.css,app.js}` nach `/root/17_sr_latch/`.
3. Stoppt eventuelle Altprozesse auf Port `8080` (erst `SIGTERM`, dann `SIGKILL` via `netstat -tlnp` bzw. `ps | awk`), um `Address already in use` beim Projektwechsel zu verhindern.
4. Setzt `chmod +x` getrennt vom Hintergrundstart und startet den Server entkoppelt via `ssh -n ... "nohup python3 /root/17_sr_latch/sr_latch_web.py --host 0.0.0.0 --port 8080 >/var/log/sr_latch_web.log 2>&1 </dev/null &"`.
5. Führt den Health-Check gegen `http://127.0.0.1:8080/api/status` über `python3` (`urllib.request`) aus, da `curl` auf dem PetaLinux-Image nicht installiert ist.

### 5. Git-Synchronisierung & Push (`grepo`)

~~~bash
GREPO_ROOT="/home/mimo3000n/git/MYD-C7Z020"
rsync -a --delete --exclude='build/' --exclude='__pycache__/' \
    ~/FPGA/myd_c7z020_v2/17_sr_latch/ "$GREPO_ROOT/projects/17_sr_latch/"

cd "$GREPO_ROOT"
grepo sparse-checkout add projects/17_sr_latch
grepo add --sparse projects/17_sr_latch
grepo commit -m "17_sr_latch: <Änderungsbeschreibung>"
grepo pull --rebase
grepo push
~~~


### Versionierung & Bitstream-Zeitstempel (`./scripts/bump_version.sh`)

- **SW/UI-Änderung:** `./scripts/bump_version.sh sw` erhöht `SW_PATCH` in `VERSION`; `sr_latch_web.py` aktualisiert damit `SW`-Badge und Cache-Buster automatisch (`./scripts/deploy.sh --no-fpga`).
- **RTL/AXI-Änderung:** `./scripts/bump_version.sh hw` erhöht `HW_PATCH` in `VERSION` und regeneriert `rtl/version.vh` für RTL und Testbench; Vivado setzt über `USE_USR_ACCESSE2=1` und `vivado/constraints.xdc` (`BITSTREAM.CONFIG.USR_ACCESS TIMESTAMP`) den exakten Build-Zeitstempel an Offset `0x1C`.

### Software- & UI-Regressionstests (`./scripts/test_sw.sh`)

Prüft `--mock`, `FakeBoardHw` (Hardware-Register-Sync nach Neustart/Moduswechsel), REST-API (`GET /api/status`, `POST /api/inputs`, `POST /api/ctrl`) und `app.js` im Node-`vm`-Sandbox-Test (`SW/UI PYTHON & API TEST: OK`, `NODE RUNTIME & CANVAS TEST: OK`).

## Bekannte Fallstricke (Gotchas)

- **PS7-Zellname in `vivado/build.tcl`:** Muss exakt `ps7` heißen, damit `myir_ps7_preset.tcl` alle Properties fehlerfrei anwendet.
- **Zynq-7000 BIF-Format:** Kein `[destination_device = pl]` in `vivado/sr_latch.bif` verwenden (dieses Attribut ist ZynqMP-only); `out\system_wrapper.bit` direkt im `all: { ... }`-Block listen.
- **SSH-Hang vermeiden:** Hintergrundprozesse auf BusyBox/PetaLinux immer mit `ssh -n` und umgeleiteten `stdout`/`stderr`/`stdin` (`>/var/log/... 2>&1 </dev/null &`) starten.
- **Sparse Checkout bei `grepo`:** Neue Projektordner vor `grepo add` erst per `grepo sparse-checkout add projects/<name>` aufnehmen und vor `grepo push` bei Bedarf `grepo pull --rebase` ausführen.

## Reproduzierbare Dashboard-Screenshots

`./scripts/make_screenshots.sh` delegiert an den gemeinsamen Wrapper `common/scripts/make_screenshots_common.sh` mit dem projektspezifischen Hook `scripts/screenshot_hook.py` (Playwright + Headless-Chromium unter `~/.venvs/playwright` gegen PEP-668). Es spielt reproduzierbare REST-Abläufe ab, aktiviert `Hold Freeze` und speichert PNGs (`1920×960`) unter `docs/images/` erst nach Selbstprüfung (`mode_transitions >= 5`, Mindestabstand zwischen Markierungen, `race_cnt >= 2`, `Q 0→1→0` bei den `NOR`-Prell-Demos, Ereignis-Check sowie `HW`/`SW`-Versionsabgleich).

- **Standard (`--mock`):** `./scripts/make_screenshots.sh` startet lokal den Mock-Server über den Hook (`sr_latch_web.py --mock`), räumt ihn sauber wieder auf und verändert das Live-Board nicht.
- **Live-Board (`--live` / `--url`):** `./scripts/make_screenshots.sh --live` (bzw. `--url http://192.168.50.2:8080`) nimmt direkt vom Zynq-7020-Board auf. **Hinweis:** Bei `--live` / `--url` führt der Hook-`teardown(ctx)` am Ende einen Reset (`mode: 0`, `race_policy: 0`, `soft_reset: 1`) aus; jedes Bild setzt seinen Startzustand selbst.

## Automatisierte Qualitäts-Gates (CI, Deploy & RTL-Guard)

- **RTL-Prüfsummen-Guard (`scripts/build.sh`):** Vergleicht den SHA-256-Hash über `rtl/*.v` mit `.rtl_sha256` und bricht ab, falls RTL geändert, aber `HW_PATCH` nicht erhöht wurde.
- **Pre-Deploy-Gate (`scripts/deploy.sh`):** Führt vor dem Board-Transfer zwingend `./scripts/sim.sh` und `./scripts/test_sw.sh` aus (`--skip-tests` als Notfall-Override).
- **GitHub Actions (`.github/workflows/17_sr_latch_ci.yml`):** Prüft `test_common.sh`, `sim_common.sh`, `sim.sh`, `test_sw.sh` und `make_screenshots.sh --mock` automatisiert bei Änderungen unter `projects/17_sr_latch/` oder `projects/common/**`.


### Aktueller Stand (`HW 0x17020001` / `SW v1.1.6`)

- Modus 3 (`D-Latch`) und Hardware-Ereignis-Log (`0x20`–`0x30`) laufen auf `192.168.50.2` mit dem auf `common/py` (`EventPoller`, `web_base`) umgestellten Backend inklusive `EventPoller.reset_delta()` in `SW v1.1.6`; Live-Screenshots (`01`–`05`) sind über den Common-Wrapper erzeugt, während `./scripts/make_screenshots.sh --live` bei Bedarf frische Board-Aufnahmen mit Teardown erfasst.
