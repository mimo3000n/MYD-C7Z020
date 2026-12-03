# 20_cdc_ringosc — Workflow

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

## 2. Simulation

`scripts/sim.sh` übersetzt `rtl/ro_ring_sim.v` (Verhaltensmodell) statt `rtl/ro_ring.v`. Beide definieren das Modul `ro_ring`, es darf immer nur eine Datei im selben Lauf stehen.

## 3. Build

- `scripts/build.sh` kopiert zusätzlich `rtl/ro_ring.v` und `vivado/constraints_impl.xdc` und holt `clocks.rpt`, `cdc_report.rpt` und `drc.rpt` ab.
- `vivado/build.tcl` bindet `constraints_impl.xdc` mit `USED_IN_SYNTHESIS false` ein.
- Die `CHECK:`-Zeile erwartet 0 FDCE/FDPE (statt 1 wie in 18) sowie 15 Ring-LUTs und 1 Ring-BUFG.
- Erwartete Meldungen, die kein Befund sind: `BD 41-737`/`41-1276` (aus dem gemeinsamen PS7-Preset), 2 × `LUTLP` als Warning im `drc.rpt`, 2 Waived-Endpunkte im `cdc_report.rpt`.
- Die Ringfrequenz ändert sich mit jedem Build (Platzierung). Nach einem neuen Build die Frequenz in README und docs/01 nicht übernehmen, sondern neu messen.

```bash
./scripts/build.sh 2>&1 | grep -E 'CHECK:|ERROR:|12-4739|Build script completed'
grep -E 'CDC-1|Waived' build/cdc_report.rpt | head
```

## 4. Board

- `pkill` fehlt im BusyBox des RootFS. Am Board liegt ein Ersatzskript `/usr/bin/pkill` auf Basis von `pgrep`. Es nimmt sich selbst und die aufrufende Shell aus, damit `ssh host 'pkill -f muster'` die eigene Sitzung nicht beendet. Die Projektskripte brauchen es nicht, `deploy.sh` stoppt alte Backends über `/proc/*/cmdline`. Kommt später `procps` ins RootFS, das Ersatzskript vorher löschen.
- XADC: Der Linux-Treiber `xadc` stellt `/sys/bus/iio/devices/iio:device0` bereit (`in_temp0_*`, `in_voltage0_vccint_*`). Im PL wird kein eigenes `XADC` instanziiert, es würde mit dem Treiber kollidieren.
- Schnelltest ohne Dashboard:

```bash
ssh root@192.168.50.2 'B=0x43C000; devmem ${B}18; devmem ${B}00 32 0x29; sleep 2.2; echo $(( $(devmem ${B}0C) * 16 )) Hz'
```

## 5. Screenshots

Live dauert der Lauf etwa 3–4 Minuten (RNG-Sweep 12 × 8 s). Im Mock erzeugt Bild 04 eine Heizrampe über `/api/mock`. Live zeigt es nur den aktuellen Verlauf, ohne Prüfung des Tempco-Werts.

## 6. CI

`.github/workflows/20_cdc_ringosc_ci.yml` wurde vom Generator als `.ci/20_cdc_ringosc_ci.yml` erzeugt und separat ins Repo-Root übernommen (Workflow Abschnitt 13).
