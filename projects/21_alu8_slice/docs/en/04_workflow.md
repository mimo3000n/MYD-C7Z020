<!-- source: ../04_workflow.md sha256:0a1b3b60dcb5039a -->
# 21_alu8_slice — Build, deploy & test workflow

`common/docs/projekt_workflow.md` applies. Deviations and additions:

## 1. Tests

~~~bash
./scripts/sim.sh        # 5 testbenches, all vectors, ~1-2 min
./scripts/test_sw.sh    # tables, model, backend, mock, JS model, ~20 s
~~~

`sim.sh` passes each testbench its own sources (`run_tb NAME SOURCE...`). `test_sw.sh` starts with `gen_tables.py --check`: if the Python model changes without the tables being regenerated, the test fails.

## 2. BIST tables

~~~bash
python3 sw/gen_tables.py          # rewrites the @@TABELLEN block in sw/alu_model.py (~15 s)
python3 sw/gen_tables.py --check  # check only
~~~

Required after every change to `alu()` in `alu_model.py` (e.g. new opcodes).

## 3. Schematics

`./scripts/gen_schematics.sh` generates `alu4_slice`, `alu8_slice_core` (slices as blocks) and `axi_alu8_slice` in `docs/schematics/`; the Xilinx mapping of the core goes to `build/` only. netlistsvg runs with a larger stack (`--stack-size=8000`), otherwise it aborts on the top level.

## 4. Vivado

`build.tcl` expects **0 FDCE** (template 18 expected one) and additionally writes `utilization_hier.rpt` (LUTs per instance) and `critical_paths.rpt` (three longest paths); `build.sh` copies both to `build/`.

## 5. Deploy

`deploy.sh` additionally copies `sw/alu_model.py` to the board. Quick check afterwards: see the example at the end of [03](03_web_dashboard.md).

## 6. Screenshots

`./scripts/make_screenshots.sh --mock` or `--live`. The hook sets the operands via the API, starts the BIST through the UI and waits until the UI shows the signature of exactly that run (live, the BIST takes only ~21 ms). After `--live` the operands are back at 00.
