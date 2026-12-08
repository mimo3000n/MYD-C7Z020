# 21_alu8_slice — Build-, Deploy- & Test-Workflow

Es gilt `common/docs/projekt_workflow.md`. Abweichungen und Ergänzungen:

## 1. Tests

~~~bash
./scripts/sim.sh        # 5 Testbenches, alle Vektoren, ≈ 1–2 min
./scripts/test_sw.sh    # Tabellen, Modell, Backend, Mock, JS-Modell, ≈ 20 s
~~~

`sim.sh` übergibt jedem Testbench seine Quellen einzeln (`run_tb NAME QUELLE…`). `test_sw.sh` beginnt mit `gen_tables.py --check`: Ändert sich das Python-Modell, ohne dass die Tabellen neu erzeugt wurden, ist der Test rot.

## 2. BIST-Tabellen

~~~bash
python3 sw/gen_tables.py          # schreibt den Block @@TABELLEN in sw/alu_model.py (≈ 15 s)
python3 sw/gen_tables.py --check  # nur prüfen
~~~

Nötig nach jeder Änderung an `alu()` in `alu_model.py` (z. B. neue Opcodes).

## 3. Schematics

`./scripts/gen_schematics.sh` erzeugt `alu4_slice`, `alu8_slice_core` (Scheiben als Blöcke) und `axi_alu8_slice` in `docs/schematics/`, die Xilinx-Abbildung des Kerns nur in `build/`. netlistsvg läuft mit größerem Stack (`--stack-size=8000`), sonst bricht es am Top-Level ab.

## 4. Vivado

`build.tcl` erwartet **0 FDCE** (die Vorlage 18 erwartete eins) und schreibt zusätzlich `utilization_hier.rpt` (LUTs je Instanz) und `critical_paths.rpt` (drei längste Pfade); `build.sh` kopiert beide nach `build/`.

## 5. Deploy

`deploy.sh` kopiert zusätzlich `sw/alu_model.py` auf das Board. Kurzprüfung danach: siehe Beispiel am Ende von [03](03_web_dashboard.md).

## 6. Screenshots

`./scripts/make_screenshots.sh --mock` oder `--live`. Der Hook setzt die Operanden über die API, startet den BIST über die UI und wartet, bis die UI die Signatur genau dieses Laufs zeigt (live dauert der BIST nur ≈ 21 ms). Nach `--live` stehen die Operanden wieder auf 00.
