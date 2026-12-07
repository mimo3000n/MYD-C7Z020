# Projekt-Workflow MYD-C7Z020 — Vorlage für jedes neue Projekt

Diese Datei beschreibt den Ablauf, der sich in den Projekten 15–18 eingespielt hat. Sie gilt für jedes neue Projekt `NN_name` im Repo `github.com/mimo3000n/MYD-C7Z020`. Platzhalter: `NN` = Projektnummer (z. B. `19`), `name` = Kurzname (z. B. `ttl_7474`), `PREFIX` = Makro-Präfix in Großbuchstaben (z. B. `TTL_7474`). Referenzprojekt für alle Beispiele ist `18_d_flipflop`.

## 1. Orte

| Ort | Pfad | Zweck |
| :--- | :--- | :--- |
| Arbeitskopie (WSL) | `~/FPGA/myd_c7z020_v2/NN_name`, gemeinsam `~/FPGA/myd_c7z020_v2/common` | **Nur hier wird bearbeitet.** |
| Repo-Clone (WSL) | `~/git/MYD-C7Z020` (sparse) | Durchgangsstation für `push_project.sh`, nie direkt bearbeiten |
| Windows-Build-Ordner | `D:/vivado_builds/NN_name` (WSL: `/mnt/d/vivado_builds/NN_name`) | Vivado-Projekt, `vivado.log`, Bitstream-Rohdaten |
| Board | `root@192.168.50.2:/root/NN_name`, Dashboard `http://192.168.50.2:8080` | immer nur ein Projekt aktiv |
| AXI4-Lite | `0x43C00000`, 64 KB | gleiche Basisadresse für alle Projekte |
| Abgleich-Stand | `~/FPGA/myd_c7z020_v2/.push_state/<proj>` | von `push_project.sh` verwaltet, nicht anfassen |

Änderungen über den GitHub-Web-Editor sind erlaubt, müssen aber vor dem nächsten Push in die Arbeitskopie: `git -C ~/git/MYD-C7Z020 pull` und dann `git -C ~/git/MYD-C7Z020 show HEAD:projects/NN_name/<pfad> > ~/FPGA/myd_c7z020_v2/NN_name/<pfad>`. Der Upstream-Check von `push_project.sh` bricht sonst ab (siehe Abschnitt 11).

## 2. Projektstruktur

```text
NN_name/
├── README.md                 Überblick, verifizierte Kennzahlen, Modi/Funktionen
├── VERSION                   einzige Versionsquelle (HW_PROJ, HW_MAJOR, HW_PATCH, SW_*)
├── rtl/
│   ├── name_core.v           Kern, rein synchron, ohne AXI
│   ├── axi_name.v            AXI4-Lite-Slave, Registerbank, Instanzen
│   ├── evt_detect.v          Statuswort-Änderungen -> Event-Log
│   └── version.vh            aus VERSION erzeugt (bump_version.sh)
├── tb/
│   ├── tb_name.v             Kern-Testbench
│   └── tb_axi_name.v         Testbench über AXI
├── sw/
│   ├── name_web.py           Backend (Board über /dev/mem, --mock ohne Board)
│   └── web_ui/index.html     Dashboard (eine Datei)
├── scripts/
│   ├── sim.sh                iverilog, beide Testbenches
│   ├── test_sw.sh            Backend + UI gegen den Mock
│   ├── bump_version.sh       Wrapper auf common/scripts/bump_version.sh mit festem PREFIX
│   ├── build.sh              Vivado + Bootgen über cmd.exe
│   ├── deploy.sh             Bitstream + Software aufs Board
│   ├── make_screenshots.sh   Wrapper auf common/scripts/make_screenshots_common.sh
│   ├── screenshot_hook.py    projektspezifische Shots mit Selbstprüfung
│   └── gen_schematics.sh     optional: Yosys + netlistsvg
├── vivado/
│   ├── build.tcl             Block-Design, Synthese, Implementierung, CHECK, Bitstream
│   ├── constraints.xdc
│   └── name.bif              Bootgen
└── docs/
    ├── 01_allgemeine_beschreibung.md
    ├── 02_verilog_deep_dive.md
    ├── 03_web_dashboard.md
    ├── 04_workflow.md        projektspezifische Ergänzungen zu dieser Datei
    ├── images/               Screenshots NN_..._name.png + README.md (automatisch)
    └── schematics/           optional
```

Gemeinsam genutzt aus `common/`: `rtl/evt_log.v` (Event-FIFO mit `status_word`), `py/fpga_common.py` und `py/web_base.py` (Register-Zugriff, `EventPoller`, `decode_evt_status`, HTTP-Server), `vivado/myir_ps7_preset.tcl` (PS7 des MYD-C7Z020), `scripts/*` (Bump, Sync, Push, Screenshots, Tests; Referenz: [skripte_referenz.md](skripte_referenz.md)). CI-Workflows liegen **nur** im Repo-Root unter `.github/workflows/`, nie im Projektordner.

## 3. Neues Projekt anlegen

```bash
cd ~/FPGA/myd_c7z020_v2
common/scripts/new_project.sh -n 20 cdc_ringosc     # Vorschau
common/scripts/new_project.sh 20 cdc_ringosc        # anlegen (Vorlage: --from 18_d_flipflop)
```

Der Generator kopiert das Referenzprojekt ohne `build/`, Bilder, Doku und alte Hilfsskripte, benennt Dateien und Bezeichner um (`18_d_flipflop` → `NN_name`, `D_FLIPFLOP` → `PREFIX`, `d_flipflop` → `name`, Projekt-Byte in `MIN_HW_VERSION` und in der AXI-Testbench), setzt `VERSION` auf HW `NN.1.0` / SW `0.1.0`, erzeugt `version.vh`, ein Doku-Gerüst und die CI-Vorlage `.ci/NN_name_ci.yml`. Danach bricht er ab, falls noch ein Name der Vorlage übrig ist, und führt `sim.sh` und `test_sw.sh` aus. Das neue Projekt ist damit sofort grün und funktional eine Kopie der Vorlage.

Danach von Hand:

1. Kern, Testbenches, Backend-Modell und Dashboard auf die neue Funktion umbauen. Event-Log, Versionsregister, Build-Zeitstempel, Mock und Screenshot-Hook bleiben. Die vom Generator gemeldeten versionsabhängigen Stellen (`0x18……`, `MIN_…_HW`) stammen aus der Vorlage und fallen dabei weg.
2. CI: `cp .ci/NN_name_ci.yml ~/git/MYD-C7Z020/.github/workflows/` und als eigenen Commit pushen (`push_project.sh` committet nur `projects/…`).
3. Erster Lauf: `./scripts/make_screenshots.sh --mock`, dann `push_project.sh -n NN_name` (legt den Abgleich-Stand an, siehe Abschnitt 11).

## 4. Versionierung

`VERSION` ist die einzige Quelle. `rtl/version.vh` wird daraus erzeugt und enthält `` `define PREFIX_HW_VERSION `` und `` `define PROJ_HW_VERSION ``. Das Versionsregister `0x18` liefert `0xNNMMPPPP`: Byte 3 = Projekt, Byte 2 = HW_MAJOR, Bytes 1–0 = HW_PATCH. Beispiel `0x18040001` = Projekt 18, Major 4, Patch 1.

| Änderung | Befehl | danach |
| :--- | :--- | :--- |
| neue HW-Funktion, Registerlayout geändert | `./scripts/bump_version.sh hw major` | Build, Deploy |
| HW ohne Funktionsänderung (Build-Flow, Preset, Constraints) | `./scripts/bump_version.sh hw patch` | Build, Deploy |
| neue SW-/UI-Funktion | `./scripts/bump_version.sh sw minor` | `deploy.sh --no-fpga` |
| SW-Fehlerbehebung | `./scripts/bump_version.sh sw patch` | `deploy.sh --no-fpga` |
| nur anzeigen | `./scripts/bump_version.sh show` | |

Der Projekt-Wrapper ruft `common/scripts/bump_version.sh` immer mit `HW_MACRO_PREFIX=PREFIX` auf. Ohne Präfix fehlt `PREFIX_HW_VERSION` in `version.vh`, und die AXI-Datei kompiliert nicht. Das Backend vergleicht die Version im Bitstream mit `VERSION` (`hw_version_expected`); das Dashboard und der Screenshot-Selbsttest schlagen bei Abweichung an. Der Mock liest seine HW-Version aus `VERSION`, nie hart codiert. Neue Register oder geänderte Bits wertet das Backend versionsabhängig aus (Konstanten `MIN_..._HW`), damit ältere Bitstreams lauffähig bleiben.

## 5. RTL-Regeln

- **Ein Takt:** alles auf `clk_fpga_0` = 100 MHz (`CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ {100}`, sonst fällt Vivado auf 50 MHz zurück). Logische Takte aus Registern werden zu 1-Takt-Enables (`clk_edge`), nie zu echten Takten.
- **Eingänge** aus Registern oder von außen über einen 2-FF-Synchronisierer mit `(* ASYNC_REG = "TRUE" *)`.
- **Keine Latches.** Kombinatorische `always @(*)` mit Default am Anfang. Der Build bricht bei einem Latch ab.
- **Asynchrone Resets nur gewollt** und dann als einzelnes FDCE/FDPE mit eigenem Prozess; die Anzahl prüft `build.tcl`.
- **Statuswort und Event-Log:** `evt_detect` schreibt bei jeder Änderung des Statusworts einen Eintrag in `common/rtl/evt_log.v`. `EVT_STATUS` (`0x20`) kommt direkt aus dessen Ausgang `status_word`: `[ADDR_W:0]` Füllstand, `[15]` overflow, `[31:16]` dropped. Sticky Flags (z. B. `viol_flag`) für Kacheln, Toggle-Bits (kippen pro Ereignis) für das Log.
- **Standardregister:** `0x18` VERSION, `0x1C` BUILD_TS (`USR_ACCESSE2`, `USE_USR_ACCESSE2=1`), `0x20`–`0x30` Event-Log wie in 17/18.
- **Sim-Parameter** (`SIM_MODE`) verkürzen lange Zähler (Prellen, Teiler) nur in der Simulation.

## 6. Simulation

```bash
../common/scripts/test_common.sh
../common/scripts/sim_common.sh     # tb_evt_log gegen Referenzmodell
./scripts/sim.sh                    # iverilog -Wall -g2012, beide Testbenches
```

Jede Testbench endet mit `Summary: n/n passed (failed=0)`; `sim.sh` bricht ohne diese Zeile ab. Prüfungen heißen nach dem Schema `Buchstabe+Nummer: Beschreibung` (z. B. `B2: Prellen auf RST …`). Für jeden behobenen Fehler gibt es eine Regressionsprüfung und eine **Gegenprobe**: Mit dem alten Stand muss die neue Prüfung fehlschlagen. Synthesefähigkeit vorab mit Yosys prüfen:

```bash
yosys -q -p "read_verilog -I rtl rtl/*.v ../common/rtl/evt_log.v; synth_xilinx -top axi_name -flatten; stat"
```

## 7. Software und Tests

- Backend: `sw/name_web.py`, auf dem Board mit `/dev/mem`, lokal mit `--mock`. Der Mock bildet das Verhalten des RTL nach (Modellfunktion, z. B. `stim_model`), mindestens so weit, dass `test_sw.sh` und die Mock-Screenshots sinnvoll sind. Grenzen des Mocks in docs/03 nennen.
- `scripts/test_sw.sh` startet Backend und HTTP-Server im Mock, prüft jede API-Route, Fehlerfälle (HTTP 400) und dass die IDs, die das Dashboard braucht, im HTML stehen. Endet mit `SW_TEST_OK`. JavaScript-Logik, die man prüfen kann, steht zwischen Markern (z. B. `// NAND-EVAL-BEGIN` / `-END`) und wird von `test_sw.sh` per Node getestet.

## 8. Build

```bash
./scripts/build.sh 2>&1 | grep -E 'CHECK:|ERROR:|Build script completed'
```

Pflichtteile von `vivado/build.tcl`:

1. PS7 aus dem gemeinsamen Preset (statt `apply_board_preset 1` ohne Board-Datei):

   ```tcl
   create_bd_cell -type ip -vlnv xilinx.com:ip:processing_system7:5.5 ps7
   set ps7_preset [file join $build_dir "common_vivado" "myir_ps7_preset.tcl"]
   if {![file exists $ps7_preset]} { error "PS7-Preset fehlt: $ps7_preset" }
   source $ps7_preset
   apply_bd_automation -rule xilinx.com:bd_rule:processing_system7 -config {make_external "FIXED_IO, DDR" apply_board_preset "0" Master "Disable" Slave "Disable"} [get_bd_cells ps7]
   ```

2. Nach `report_timing_summary` und `report_utilization`, **vor** dem Kopieren des Bitstreams:

   ```tcl
   set wns [get_property SLACK [get_timing_paths -setup -max_paths 1 -nworst 1]]
   set whs [get_property SLACK [get_timing_paths -hold  -max_paths 1 -nworst 1]]
   set n_latch [llength [get_cells -hier -quiet -filter {PRIMITIVE_TYPE =~ REGISTER.LATCH.*}]]
   set n_async [llength [get_cells -hier -quiet -filter {REF_NAME == FDCE || REF_NAME == FDPE}]]
   puts "CHECK: WNS=$wns ns WHS=$whs ns Latches=$n_latch FDCE/FDPE=$n_async"
   if {$wns < 0 || $whs < 0} { error "Timing nicht erfuellt: WNS=$wns WHS=$whs" }
   if {$n_latch != 0} { error "Latches im Design: $n_latch" }
   ```

   Hat das Projekt eine feste Zahl gewollter FDCE (in 18 genau 1), zusätzlich darauf prüfen.

Pflichtteile von `scripts/build.sh`: `set -euo pipefail`; RTL, `common/rtl/evt_log.v` und `common/vivado/myir_ps7_preset.tcl` in den Windows-Build-Ordner kopieren und CRLF entfernen; **vor** dem Vivado-Lauf alte `.bit`/`.bit.bin` im Windows-Ordner und in `build/` löschen, damit nach einem Abbruch kein Altstand für `deploy.sh` liegen bleibt. Die Meldung „UNC-Pfade werden nicht unterstützt“ von `cmd.exe` ist harmlos; die Fehlermeldung eines Tcl-`error` steht im `vivado.log` des Windows-Ordners.

Kennzahlen nach dem Build:

```bash
awk '/WNS\(ns\)/{getline; getline; print "WNS",$1,"TNS",$2,"Endpoints",$4,"WHS",$5,"THS",$6,"WPWS",$9; exit}' build/timing_summary.rpt
grep -E '^\| (Slice LUTs|Slice Registers|LUT as Memory)\b' build/utilization.rpt | head -3
grep -E '^\| (FDRE|FDSE|FDCE|FDPE|LDCE|LDPE) ' build/utilization.rpt
awk '/^Min Delay Paths/{f=1} f&&/Source:|Destination:/{print; n++} n==2{exit}' build/timing_summary.rpt
```

Ein kleiner Hold-Puffer am LUTRAM-Eingang des Event-FIFOs (`wr_data_reg` → `DIA`) ist bekannt und unkritisch; erst ein negativer Wert ist ein Befund.

## 9. Deploy

```bash
./scripts/deploy.sh             # Simulation, SW-Test, Bitstream + Software, Neustart des Backends
./scripts/deploy.sh --no-fpga   # nur Software (nach reinem SW-Bump)
curl -s http://192.168.50.2:8080/api/status | python3 -m json.tool | head -20
```

`version` muss `hw_version_expected` entsprechen. Ein Deploy ersetzt das Programm des vorher aktiven Projekts am Board.

## 10. Screenshots

```bash
./scripts/make_screenshots.sh --mock    # ohne Board, auch in der CI
./scripts/make_screenshots.sh --live    # gegen das Board, vor jedem Commit mit HW- oder UI-Änderung
./scripts/make_screenshots.sh --live --only 05
```

`screenshot_hook.py` liefert `SHOT_IDS`, `READ_UI_JS` (liest Werte aus dem DOM) und `run_shots(page, ctx)`. Jeder Shot stellt einen definierten Zustand her und ruft `freeze_and_save(page, "NN_NN_name.png", validator, min_history=…, shot_id="NN")`. Der Validator prüft, was das Bild zeigen soll, und wirft sonst einen Fehler; so landet kein falsches Bild in der Doku. Das gemeinsame Skript prüft zusätzlich HW- und SW-Badge gegen `VERSION` und schreibt `docs/images/README.md`. Lokal ohne Playwright im System: `PW_VENV=<venv mit playwright>`.

## 11. Commit und Push

Immer zuerst die Vorschau, dann der Commit:

```bash
cd ~/FPGA/myd_c7z020_v2
common/scripts/push_project.sh -n NN_name                       # Vorschau, nichts committet
common/scripts/push_project.sh -m "NN_name: Titel" -b "Text" NN_name
common/scripts/push_project.sh -m "common/NN: …" common NN_name  # mehrere Ordner in einem Commit
```

Ablauf von `push_project.sh`: Upstream-Check → Tests (`sim.sh`, `test_sw.sh`; `--no-test` überspringt) → Sync per `sync_to_repo.sh` (nur die genannten Ordner, `.gitignore` beachtet) → Liste der Änderungen → Passwort-Check (`passw|sshpass|secret`, Token mit Wert) → Bestätigung `j/N` → `pull --rebase --autostash` → Push → neuer Abgleich-Stand.

**Upstream-Check:** Für jeden Ordner merkt sich das Skript in `.push_state/` den Repo-Commit des letzten Abgleichs. Vor dem Sync holt es den Repo-Stand und bricht ab, wenn seitdem im Repo geänderte Dateien in der Arbeitskopie anders aussehen (typisch: Web-Edit). Übernehmen wie in Abschnitt 1, oder bewusst mit `--force` überschreiben. Für ein neues Projekt legt der erste Lauf ohne Änderungen (`-n`, „Keine Aenderungen“) den Stand an.

Vor dem Commit die Vorschau lesen: Es dürfen nur die erwarteten Dateien erscheinen. Fremde Dateien bedeuten, dass die Arbeitskopie vom Repo abweicht.

## 12. Dokumentation

- **README.md:** Kurzbeschreibung, Abschnitt `## Verifizierte Kennzahlen (`HW 0x…` / `SW v…`, Vivado 2026.2)` mit Build-Zeitstempel und `USR_ACCESSE2`-Wert, Tabelle Takt, Timing Setup/Hold/Pulse Width, Slice LUTs, Slice Registers (FDRE/FDSE/FDCE), Latches, Simulation (`n/n` je Testbench), Board-Messung; ein Satz zur Änderung gegenüber der Vorversion; Modi bzw. Funktionen; Grenzen des Modells.
- **docs/01:** Funktion und Theorie, Messergebnisse vom Board.
- **docs/02:** Module, Prozesse, Registertabelle (Adresse, Name, R/W, Bits), Testbenches mit Prüfungsanzahl und Inhalt.
- **docs/03:** Architektur des Dashboards, Aufbau der Seite, Screenshots mit Beschreibung (Überschrift nennt HW/SW-Version der Bilder), REST-Endpunkte.
- **docs/04:** nur projektspezifische Abweichungen von dieser Datei.
- Nach jedem Release: Wissensbasis „FPGA & Digitaltechnik – Wissensbasis“ (Kapitel des Projekts: Stand, Registertabelle, Kennzahlen, Lehren) und das Projekt-Dokument im claude.ai-Projekt „FPGA“ nachziehen.

## 13. CI

`.github/workflows/NN_name_ci.yml` im Repo-Root, ausgelöst bei Änderungen unter `projects/NN_name/**` und `projects/common/**`. Schritte: `actions/checkout@v7`, `actions/setup-node@v7` mit Node `24`, `iverilog` und Playwright installieren, `common/scripts/test_common.sh`, `common/scripts/sim_common.sh`, `./scripts/sim.sh`, `./scripts/test_sw.sh`, `./scripts/make_screenshots.sh --mock`, Bilder als Artefakt hochladen (`actions/upload-artifact@v7`).

## 14. Arbeiten mit Claude (Patch-Blöcke)

- Claude liest das Repo nur und committet nie; Commits laufen über `push_project.sh`.
- Code kommt als WSL-Einfügeblock ≤ 4 KB: `set +H` am Anfang, Dateien per `cat > datei <<'EOF'` (Anführungszeichen verhindern Expansion), keine Tabs (Bash-Completion beim Einfügen), kein `exit` (schließt das Terminal).
- Jeder Block prüft vorher den Ausgangsstand und nachher das Ergebnis mit `sha256sum -c`. Größere Änderungen kommen als `diff -rN -U1`-Patch in Teilblöcken, angewendet mit `patch -p1` nach `--dry-run`.
- Hilfsdateien liegen in `~/FPGA/myd_c7z020_v2/_patch_*` und werden nach dem Commit gelöscht.

## 15. Release-Checkliste

1. Repo-Stand holen (macht `push_project.sh` selbst; bei Web-Edits Abschnitt 1).
2. Änderung in der Arbeitskopie, Patch-Block mit `sha256sum -c` vorher/nachher.
3. `../common/scripts/sim_common.sh` (wenn `common` betroffen), `./scripts/sim.sh`, `./scripts/test_sw.sh`.
4. Version erhöhen (Abschnitt 4).
5. Bei HW-Änderung: `./scripts/build.sh`, `CHECK:`-Zeile prüfen, Kennzahlen auslesen (Abschnitt 8).
6. `./scripts/deploy.sh` (oder `--no-fpga`), `/api/status` prüfen, Funktion am Board testen.
7. `./scripts/make_screenshots.sh --live`: alle Shots `OK`.
8. README-Kennzahlen und docs aktualisieren.
9. `push_project.sh -n`, Dateiliste prüfen, dann mit `-m`/`-b` committen.
10. Wissensbasis und Projekt-Dokument nachziehen.

## 16. Bekannte Stolpersteine

| Symptom | Ursache | Abhilfe |
| :--- | :--- | :--- |
| AXI-Datei kompiliert nicht, `PREFIX_HW_VERSION` fehlt | `bump_version.sh` aus `common` ohne Präfix aufgerufen | Projekt-Wrapper benutzen |
| Dashboard/Screenshot meldet falsche HW-Version | `VERSION` nicht zum Bitstream passend, oder Mock-Version hart codiert | Bump + Build, Mock aus `VERSION` lesen |
| Workflow läuft auf GitHub nicht | `.github` im Projektordner | nur im Repo-Root |
| Web-Edit verschwindet nach Push | Sync aus veralteter Arbeitskopie | Upstream-Check beachten, Datei übernehmen |
| `pull --rebase` scheitert | lokale Änderungen im Repo-Clone | `--autostash` (im Skript), Repo-Clone nicht bearbeiten |
| Deploy spielt alten Bitstream | Vivado-Abbruch ließ alten `.bit.bin` liegen | `build.sh` löscht alte Bitstreams vor dem Lauf |
| Block bricht beim Einfügen ab oder Terminal schließt | Block > 4 KB, Tabs, `exit` oder `!` ohne `set +H` | Regeln aus Abschnitt 14 |
| Event-Log markiert jedes Event als Verletzung | sticky Flag statt Ereignisbit | Toggle-Bit pro Ereignis, Auswertung gegen das vorige Event |
| Ereignisse fehlen im Log | Event-FIFO (64) übergelaufen | `EVT_STATUS` overflow/dropped anzeigen, Zähler bleiben exakt |
