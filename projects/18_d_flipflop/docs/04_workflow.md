# 18_d_flipflop — Build-, Deploy- & Test-Workflow

Bearbeitet wird nur in der WSL-Arbeitskopie `~/FPGA/myd_c7z020_v2/18_d_flipflop`. Das Repo unter `~/git/MYD-C7Z020` ist reine Durchgangsstation.

## 1. Tests

```bash
cd ~/FPGA/myd_c7z020_v2/18_d_flipflop
../common/scripts/test_common.sh
../common/scripts/sim_common.sh
./scripts/sim.sh        # tb_d_flipflop 28/28, tb_axi_d_flipflop 20/20
./scripts/test_sw.sh    # SW_TEST_OK
```

## 2. Version erhöhen

Einzige Quelle ist `VERSION`; `rtl/version.vh` wird daraus erzeugt. `scripts/bump_version.sh` ruft `common/scripts/bump_version.sh` mit dem festen Präfix `D_FLIPFLOP` auf und prüft danach, ob `D_FLIPFLOP_HW_VERSION` in `version.vh` steht:

```bash
./scripts/bump_version.sh hw patch   # nach RTL-Änderung, danach Build
./scripts/bump_version.sh sw patch   # nach SW/UI-Änderung, version.vh bleibt gleich
./scripts/bump_version.sh show       # aktuellen Stand anzeigen
```

Das gemeinsame Skript direkt aufzurufen ist möglich, dann aber nur mit `HW_MACRO_PREFIX=D_FLIPFLOP`. Ohne Präfix fehlt `D_FLIPFLOP_HW_VERSION`, und `axi_d_flipflop.v` kompiliert nicht.

## 3. Schematics (Yosys + netlistsvg)

```bash
./scripts/gen_schematics.sh
```

## 4. Vivado 2026.2 + Bootgen

```bash
./scripts/build.sh
```

Gebaut wird unter `D:\vivado_builds\18_d_flipflop`, Berichte landen in `build/`. Prüfen nach jedem Build:

```bash
grep -E "All user specified timing constraints are met" build/timing_summary.rpt
grep -E "^\| (FDRE|FDCE|FDSE|LDCE|LDPE) " build/utilization.rpt   # genau 1 FDCE, kein LDCE/LDPE
grep -iE "latch|multi-driven|CRITICAL WARNING" \
  /mnt/d/vivado_builds/18_d_flipflop/prj/d_flipflop_proj.runs/synth_1/runme.log
```

`vivado/build.tcl` braucht `CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ {100}`, sonst fällt Vivado auf 50 MHz zurück. Die PS7-Einstellungen (DDR, MIO, Takte des MYD-C7Z020) kommen seit `0x18040001` aus dem gemeinsamen Preset `common/vivado/myir_ps7_preset.tcl`, das `scripts/build.sh` nach `common_vivado/` im Windows-Build-Ordner kopiert; vorher lief die Automation mit `apply_board_preset 1` ohne Board-Datei und damit mit Vivado-Standardwerten. Das Bitstream selbst konfiguriert den PS nicht (das macht der Bootloader), die Umstellung ändert also nichts am Verhalten, sondern hält das Block-Design gleich wie in Projekt 15–17. Nach dem Vivado-Lauf schreibt `build.tcl` eine Zeile `CHECK: WNS=… WHS=… Latches=… FDCE=…` und bricht bei negativem Slack, einem Latch oder FDCE ≠ 1 ab. Die Meldung „UNC-Pfade werden nicht unterstützt“ von `cmd.exe` ist harmlos.

## 5. Deploy

```bash
./scripts/deploy.sh             # Bitstream + Software
./scripts/deploy.sh --no-fpga   # nur Software und VERSION
```

Am Ende zeigt `deploy.sh` `/api/status`; `version` und `hw_version_expected` müssen gleich sein. Das Backend startet per `setsid` entkoppelt, Log unter `/var/log/d_flipflop_web.log` auf dem Board.

## 6. Screenshots

```bash
./scripts/make_screenshots.sh --live   # vom Board, für docs/images
./scripts/make_screenshots.sh --mock   # ohne Board, so läuft es in der CI
```

Beide schreiben nach `docs/images/`. Ins Repo gehören die Live-Bilder, also `--live` zuletzt ausführen.

## 7. Commit & Push

```bash
cd ~/FPGA/myd_c7z020_v2
common/scripts/push_project.sh -n 18_d_flipflop                 # Vorschau
common/scripts/push_project.sh -m "Titel" -b "Text" 18_d_flipflop
```

Das Skript führt die Tests aus, synchronisiert mit `sync_to_repo.sh`, zeigt die Änderungen, prüft auf Passwörter, fragt nach und committet nur `projects/<PROJ>`.
