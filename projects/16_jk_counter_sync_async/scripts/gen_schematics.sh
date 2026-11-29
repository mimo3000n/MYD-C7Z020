#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

OUT="docs/schematics"
mkdir -p "$OUT"

prune_top() {
    python3 - "$1" "$2" <<'PY'
import json, sys
path, top = sys.argv[1], sys.argv[2]
with open(path) as f:
    data = json.load(f)
data["modules"] = {top: data["modules"][top]}
with open(path, "w") as f:
    json.dump(data, f)
PY
}

echo "[SCHEM] Generating jk_counter_sync_rtl.svg..."
yosys -q -p "
  read_verilog rtl/jk_flipflop_core.v rtl/jk_counter_sync.v;
  hierarchy -check -top jk_counter_sync;
  proc; opt;
  write_json $OUT/jk_counter_sync_rtl.json
"
prune_top "$OUT/jk_counter_sync_rtl.json" jk_counter_sync
netlistsvg "$OUT/jk_counter_sync_rtl.json" -o "$OUT/jk_counter_sync_rtl.svg"

echo "[SCHEM] Generating jk_counter_async_rtl.svg..."
yosys -q -p "
  read_verilog rtl/jk_flipflop_core.v rtl/jk_counter_async.v;
  hierarchy -check -top jk_counter_async;
  proc; opt;
  write_json $OUT/jk_counter_async_rtl.json
"
prune_top "$OUT/jk_counter_async_rtl.json" jk_counter_async
netlistsvg "$OUT/jk_counter_async_rtl.json" -o "$OUT/jk_counter_async_rtl.svg"

echo "[SCHEM] Generating jk_counter_sync_xilinx.svg (Xilinx 7-series)..."
yosys -q -p "
  read_verilog rtl/jk_flipflop_core.v rtl/jk_counter_sync.v;
  synth_xilinx -family xc7 -top jk_counter_sync -flatten;
  write_json $OUT/jk_counter_sync_xilinx.json
"
prune_top "$OUT/jk_counter_sync_xilinx.json" jk_counter_sync
netlistsvg "$OUT/jk_counter_sync_xilinx.json" -o "$OUT/jk_counter_sync_xilinx.svg"

echo "[SCHEM] Generating axi_jk_counter_rtl.svg..."
yosys -q -p "
  read_verilog rtl/jk_flipflop_core.v rtl/jk_counter_sync.v rtl/jk_counter_async.v rtl/axi_jk_counter.v;
  hierarchy -check -top axi_jk_counter;
  proc; opt;
  write_json $OUT/axi_jk_counter_rtl.json
"
prune_top "$OUT/axi_jk_counter_rtl.json" axi_jk_counter
netlistsvg "$OUT/axi_jk_counter_rtl.json" -o "$OUT/axi_jk_counter_rtl.svg"

rm -f "$OUT"/*.json
ls -lh "$OUT"/*.svg
