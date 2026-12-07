# 19_ttl_7474 — Build-, Deploy- & Test-Workflow

*English version: [en/04_workflow.md](en/04_workflow.md)*

Bearbeitet wird nur in der WSL-Arbeitskopie `~/FPGA/myd_c7z020_v2/19_ttl_7474`. Das Repo unter `~/git/MYD-C7Z020` ist reine Durchgangsstation. Das Projekt wurde mit `common/scripts/new_project.sh 19 ttl_7474` aus 18 erzeugt.

## 1. Tests

~~~bash
cd ~/FPGA/myd_c7z020_v2/19_ttl_7474
./scripts/sim.sh        # tb_ttl7474_nand 81/81, tb_ttl_7474 49/49, tb_axi_ttl_7474 38/38
./scripts/test_sw.sh    # SW_TEST_OK (59 Checks), HW_SMOKE_MOCK_OK
~~~

`test_sw.sh` startet das Backend mit dem taktgenauen Mock, prüft die REST-API und die Seite und lässt danach `sw/hw_smoke.py` gegen das Mock laufen.

## 2. Version erhöhen

~~~bash
./scripts/bump_version.sh hw patch   # nach RTL-Änderung, danach Build
./scripts/bump_version.sh sw patch   # nach SW/UI-Änderung
./scripts/bump_version.sh show
~~~

## 3. Vivado 2026.2 + Bootgen

~~~bash
./scripts/build.sh 2>&1 | grep -E 'CHECK:|ERROR:|Build script completed'
~~~

`vivado/build.tcl` bricht ab bei negativem Slack, einem Latch oder **einem einzigen FDCE/FDPE**: Das Design braucht keine asynchronen Flipflops, PRE_n und CLR_n sind synchrone Logik zum 100-MHz-Takt. Log unter `/mnt/d/vivado_builds/19_ttl_7474/vivado.log`.

## 4. Board-Kurztest ohne Dashboard

~~~bash
./scripts/hw_smoke.sh                          # lädt den Bitstream, Prüfungen 1–8
./scripts/hw_smoke.sh --runs 3000 --jit-p 3    # Metastabilität mit schwachem Rauschen
~~~

Gibt Version, Grundfunktion, das Rennen über AXI, die Setup/Hold-Tabelle des Gattermodells und die Metastabilitäts-Statistik (Histogramm, τ, erwartete und gemessene ungelöste Fälle) aus. Ab `0x1902` prüft Schritt 6 das Rennfenster bei Laufzeit 4: Transport `N×13 X×7 A×9`, Trägheit `N×16 X A×12`. Ab `0x1903` prüft Schritt 7 GDLY (Rücklesen) und vier Sweeps −8 … +8 mit Laufzeit je Gatter: alle 1/1 und G5 ↑4 ↓1 `N×8 X A×8`, G4 ↑1 ↓4 `N×5 X A×11`, G3 ↑1 ↓4 `N×12 A×5`. Ab `0x1904` prüft Schritt 8 das Unruhe-Profil: ein sauberes D → 1 muss `TG 0x02108021 T 0x000C000A LO 2` liefern, und in 300 Rennen mit p = 1/4 müssen G3/G4 öfter wechseln als G5/G6. Die Ausgabe landet auch in `build/hw_smoke_<Zeit>.txt`. Das Skript beendet ein laufendes Web-Backend; danach `deploy.sh --no-fpga`.

## 5. Deploy

~~~bash
./scripts/deploy.sh                      # sim.sh, test_sw.sh, Bitstream + Software
./scripts/deploy.sh --no-fpga            # test_sw.sh, nur Software und VERSION
./scripts/deploy.sh --no-fpga --no-test  # nur kopieren und starten
~~~

Kopiert werden `sw/ttl_7474_web.py`, `sw/web_ui/index.html`, `VERSION` und `common/py`. Das Mock-Modell `ttl7474_sim.py` braucht das Board nicht. Das Skript listet jede Datei mit Größe und SHA-256 (16 Zeichen), vergleicht die Prüfsummen danach auf dem Board und wartet bis zu 20 s auf das Web-Backend; antwortet es nicht, zeigt es das Ende von `/var/log/ttl_7474_web.log`. Früher wartete es nur 1,2 s und brach mit `TimeoutError` ab, wenn das Backend etwas länger brauchte.

## 6. Screenshots

~~~bash
./scripts/make_screenshots.sh --live   # vom Board, für docs/images
./scripts/make_screenshots.sh --mock   # ohne Board
~~~

Der Hook `scripts/screenshot_hook.py` prüft jedes Bild: Gatterwerte im Schaltbild gegen die API und gegen die NAND-Gleichungen, Sweep-Muster `NNNNXAAA`, τ zwischen 1,5 und 4, Kette Q1 = Q2 = 1, bei Bild 08 (Laufzeit 4, Trägheit) das Muster `N×16 X A×12` und 0 ungelöste Fälle, bei Bild 09 (G4 1/4) `N×5 X A×11` und die Messung bei Offset −3, bei Bild 10 (G5 3/3) die Profilzeile mit mehr Wechseln in G3/G4 als in G5/G6 und einem Ausgang mehr als 3 Takte nach dem Eingang. Vor jedem Bild setzt der Hook Laufzeit, Trägheit und „je Gatter“ zurück (aus, alle Gatter 1/1). Bild 01 prüft, dass die Auswahlen dann 1/1 zeigen und abgeblendet sind, Bild 09, dass sie die Werte des Boards zeigen. Mock und Board bestehen dieselben Prüfungen.

## 7. Bildtafeln (optional)

`scripts/import_images.sh` übernimmt generierte Erklärgrafiken aus dem Windows-Download-Ordner nach `docs/images/` und trägt sie in `docs/19_ttl_7474_doku.md` ein (Auswahl per Nummer, Vorschau mit `feh`).

## 8. Commit & Push

~~~bash
cd ~/FPGA/myd_c7z020_v2
common/scripts/push_project.sh -n common 19_ttl_7474            # Vorschau
common/scripts/push_project.sh -m "Titel" -b "Text" common 19_ttl_7474
~~~

`common` gehört dazu, weil `fpga_common.py` geändert wurde (32-Bit-Zugriff, `EventPoller.reset_time()`). Vorher `*.bak_*` aus `common/py` entfernen.
