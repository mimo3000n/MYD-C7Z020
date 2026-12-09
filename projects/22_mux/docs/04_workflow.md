# 22_mux — Build-, Deploy- & Test-Workflow

Es gilt `common/docs/projekt_workflow.md`. Angelegt mit `common/scripts/new_project.sh --from 99_bbtpl 22 mux`.

## 1. Simulation

~~~bash
./scripts/sim.sh                 # alle tb_*.v, Gegenproben BUG_*, Latch-Pruefung (Yosys)
./scripts/sim.sh tb_mux          # nur den Kern
sed -n '/X-Tabelle/,$p' build/tb_mux.log    # X-Tabelle ansehen
~~~

Einzelne Gegenprobe von Hand: `iverilog -g2012 -I rtl -D BUG_CASE -s tb_mux -o /tmp/t.vvp rtl/*.v ../common/rtl/evt_log.v tb/tb_mux.v && vvp -n /tmp/t.vvp`

## 2. Backend-Tests

~~~bash
./scripts/test_sw.sh             # Mock: IO_SPEC, core_model, API, Events, SNAP
~~~

## 3. Schaltpläne

~~~bash
./scripts/gen_schematics.sh      # docs/schematics/*_rtl.svg, build/mux_core_xilinx.svg, Yosys-Zellzahl
~~~

## 4. Vivado

~~~bash
./scripts/build.sh
grep -m1 -A14 'Max Delay Paths' build/timing_summary.rpt | grep -E 'Slack|Source:|Destination:|Logic Levels'
cat build/cells.rpt              # Zellen je Kern-Instanz
~~~

Harte Checks (Abbruch ohne Bitstream): WNS/WHS ≥ 0, Latches = 0, FDCE = 0, `EXPECT_CELLS` (6 Zeilen `CHECK-CELLS`). Die Synthese des Moduls läuft out-of-context; ihre Meldungen stehen in `prj/mux_proj.runs/design_1_axi_mux_0_0_synth_1/runme.log`, nicht in `vivado.log`.

## 5. Deploy

~~~bash
./scripts/deploy.sh              # Tests, Bitstream laden, Backend starten, Status abfragen
~~~

Danach `http://192.168.50.2:8080`. Kontrolle: HW-Badge `0x22010000`, Build-Zeitstempel = letzter Build.

## 6. Screenshots

~~~bash
./scripts/make_screenshots.sh --mock     # ohne Board (Standard)
./scripts/make_screenshots.sh --live     # gegen das Board
~~~

## 7. Logikanalysator (DSLogic an J13)

Belegung in [02](02_verilog_deep_dive.md#j13-belegung). In Stufe 1 lohnt vor allem: Trigger an J13-8 (Puls 10 ns je Änderung von x) und der Mux als Serialisierer (sel an J13-1/3, mux4 an J13-7, Teiler z. B. 10). Die Hazard-Messungen kommen mit Stufe 2.
