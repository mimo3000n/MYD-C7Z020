# 20_cdc_ringosc — Workflow

*English version: [en/04_workflow.md](en/04_workflow.md)*

Es gilt `common/docs/projekt_workflow.md`. Abweichungen und Ergänzungen:

## 1. Entstehung

Angelegt mit `common/scripts/new_project.sh 20 cdc_ringosc` aus `18_d_flipflop` (erster Nutzer des Generators, HW 20.1.0 / SW 0.1.0). Danach in Stufen umgebaut, jede mit eigenem Versionsschritt:

| Stufe | Inhalt | Version |
| :-: | :--- | :--- |
| 1 | RTL und Testbenches (Ring, Kern, AXI) | HW 20.2.0 (`hw major`, neue Registerkarte) |
| 2 | XDC, `build.tcl`, `build.sh` für den Ring | – |
| 2b | `constraints_impl.xdc`, CDC-Waiver | HW 20.2.1 (`hw patch`, nur Constraints) |
| 3 | Backend mit Mock, XADC, Auswertung | SW 0.2.0, Fehlerbehebung Torfenster SW 0.2.1 |
| 4 | Dashboard, Screenshot-Hook | SW 0.3.0, Fehlerbehebung Hook-Timing SW 0.3.1 |
| 5 | REF-Ring, Messtor, DC-Stress, Heizer, LA-Ausgänge an J13 | HW 20.3.0 |
| 5b | Heizgruppen als Abstandsreihe, BTI-Leiste im Dashboard | HW 20.3.1, SW 0.4.0 |
| 6 | periodisches Heizen (`heat_per`) als Lock-in-Referenz | HW 20.4.0, SW 0.5.0 |
| 6b | `EventPoller.reset_time()` nach `soft_reset` | SW 0.5.1 |

## 2. Simulation

`scripts/sim.sh` übersetzt `rtl/ro_ring_sim.v` (Verhaltensmodell) statt `rtl/ro_ring.v`. Beide definieren das Modul `ro_ring`, es darf immer nur eine Datei im selben Lauf stehen.

## 3. Build

- `scripts/build.sh` kopiert zusätzlich `rtl/ro_ring.v` und `vivado/constraints_impl.xdc` und holt `clocks.rpt`, `cdc_report.rpt` und `drc.rpt` ab.
- `vivado/build.tcl` bindet `constraints_impl.xdc` mit `USED_IN_SYNTHESIS false` ein.
- Die `CHECK:`-Zeile erwartet 0 FDCE/FDPE (statt 1 wie in 18), je 15 LUTs und 1 BUFG für DUT und REF, 30 fest platzierte Ring-LUTs (`LOC=30`), 16 384 Heiz-FFs und `SRL=0`. `CHECK-HEAT` zeigt die tatsächliche Lage der Heizgruppen; sie muss nach jedem Build mit der Tabelle in docs/01 Abschnitt 6 übereinstimmen, sonst sind die Heizer-Messungen nicht vergleichbar.
- `build.sh` kopiert zusätzlich `vivado/pmod_j13_la.xdc`.
- Erwartete Meldungen, die kein Befund sind: `BD 41-737`/`41-1276` (aus dem gemeinsamen PS7-Preset), 2 × `LUTLP` als Warning im `drc.rpt`, 2 Waived-Endpunkte im `cdc_report.rpt`.
- Die Ringfrequenz ändert sich mit jedem Build (Platzierung). Nach einem neuen Build die Frequenz in README und docs/01 nicht übernehmen, sondern neu messen.

```bash
./scripts/build.sh 2>&1 | grep -E 'CHECK:|CHECK-HEAT:|ERROR:|12-4739|Build script completed'
grep -E 'CDC-1|Waived' build/cdc_report.rpt | head
```

Die `CHECK`-Zeilen nur in `/mnt/d/vivado_builds/20_cdc_ringosc/vivado.log` lesen. `grep … | tail` über mehrere Logdateien liefert die Zeilen der alphabetisch letzten Datei, nicht der neuesten.

## 4. Board

- `pkill` fehlt im BusyBox des RootFS. Am Board liegt ein Ersatzskript `/usr/bin/pkill` auf Basis von `pgrep`. Es nimmt sich selbst und die aufrufende Shell aus, damit `ssh host 'pkill -f muster'` die eigene Sitzung nicht beendet. Die Projektskripte brauchen es nicht, `deploy.sh` stoppt alte Backends über `/proc/*/cmdline`. Kommt später `procps` ins RootFS, das Ersatzskript vorher löschen.
- XADC: Der Linux-Treiber `xadc` stellt `/sys/bus/iio/devices/iio:device0` bereit (`in_temp0_*`, `in_voltage0_vccint_*`). Im PL wird kein eigenes `XADC` instanziiert, es würde mit dem Treiber kollidieren.
- Schnelltest ohne Dashboard:

```bash
ssh root@192.168.50.2 'B=0x43C000; devmem ${B}18; devmem ${B}00 32 0x29; sleep 2.2; echo $(( $(devmem ${B}0C) * 16 )) Hz'
```

## 5. Screenshots

Live dauert der Lauf etwa 3–4 Minuten (RNG-Sweep 12 × 8 s). Im Mock erzeugt Bild 04 eine Heizrampe über `/api/mock`. Live zeigt es nur den aktuellen Verlauf, ohne Prüfung des Tempco-Werts.

## 6. Messungen mit dem Logikanalysator (DSLogic U3Pro16 an J13)

- **Anschluss:** J13 Pin 9/10 = GND, 11/12 = 3,3 V, Pin 1 am Dreieck. Das ist nicht der Digilent-Standard; vor dem Anklemmen im Schaltplan prüfen.
- **DSView:** für Latenzmessungen Buffer Mode, 3 Kanäle, 1 GHz, 1 ms, Schwelle 1,6 V. Für Heizer-Messungen Stream Mode 50 MHz über Sekunden bis Minuten. Export als CSV (Compressed data) nach `C:\Users\mimo3`, von dort nach `~/FPGA/meas/20_cdc_ringosc` kopieren.
- **Auswertung** (alle in `scripts/`, Kanäle standardmäßig 0 1 2):

| Skript | Aufruf | Zweck |
| :--- | :--- | :--- |
| `la_latency.py` | `datei.csv [ch_async ch_sync ch_clk]` | Latenz des Synchronisierers in Pin-Takten, Phase der asynchronen Flanke |
| `la_heatstep.py` | `datei.csv [fenster_ms=10] [ch_dut ch_ref ch_heat]` | Frequenz in Fenstern um einen Heizsprung |
| `la_heatgroups.py` | `datei.csv [ch_dut ch_ref ch_heat]` | alle Phasen einer Gruppen-Sequenz, jede gegen die Sekunde davor |
| `la_lockin.py` | `datei.csv [fenster_ms=1] [ch_dut ch_ref ch_heat]` | Faltung auf eine mittlere Heizperiode → `*_fold.tsv` |
| `la_fold2tau.py` | `a_fold.tsv [b_fold.tsv …]` | Sprung plus zwei Zeitkonstanten, je Datei und gemeinsam |

- **Ablage:** ausgewertete Kurven, Faltungen und Grafiken im Repo unter `docs/meas_2026-12/`. Die DSView-Rohdaten (≈ 7,5 GB) liegen gzip-archiviert unter `D:\fpga_meas\20_cdc_ringosc` und gehören nicht ins Repo.

## 7. CI

`.github/workflows/20_cdc_ringosc_ci.yml` wurde vom Generator als `.ci/20_cdc_ringosc_ci.yml` erzeugt und separat ins Repo-Root übernommen (Workflow Abschnitt 13).
