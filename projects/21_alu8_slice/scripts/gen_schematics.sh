#!/usr/bin/env bash
# gen_schematics.sh - Schaltplaene (yosys + netlistsvg) fuer 21_alu8_slice
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p docs/schematics build
CORE="rtl/alu4_slice.v rtl/alu8_slice_core.v"
# netlistsvg rekursiert tief: Top-Level mit ~170 Zellen braucht mehr als den Node-Standard-Stack (~1 MB)
nsvg() { ( ulimit -s 65536 2>/dev/null || true; node --stack-size=8000 "$(command -v netlistsvg)" "$@" ); }

# 1. alu4_slice: eine Scheibe (RTL-Struktur)
yosys -q -p "
  read_verilog rtl/alu4_slice.v;
  prep -top alu4_slice;
  opt_clean;
  write_json build/alu4_slice_rtl.json
"
nsvg build/alu4_slice_rtl.json -o docs/schematics/alu4_slice_rtl.svg

# 2. alu8_slice_core: zwei Scheiben als Bloecke, B-/Cin-Auswahl und Flags
yosys -q -p "
  read_verilog $CORE;
  prep -top alu8_slice_core;
  opt_clean;
  write_json build/alu8_slice_core_rtl.json
"
python3 -c '
import json
p = "build/alu8_slice_core_rtl.json"
d = json.load(open(p))
d["modules"] = {"alu8_slice_core": d["modules"]["alu8_slice_core"]}
json.dump(d, open(p, "w"))
'
nsvg build/alu8_slice_core_rtl.json -o docs/schematics/alu8_slice_core_rtl.svg

# 3. alu8_slice_core flach auf Xilinx 7-Series abgebildet (nur lokal in build/)
yosys -q -p "
  read_verilog $CORE;
  synth_xilinx -family xc7 -top alu8_slice_core -flatten;
  opt_clean;
  write_json build/alu8_slice_core_xilinx.json
"
python3 -c '
import json
p = "build/alu8_slice_core_xilinx.json"
d = json.load(open(p))
d["modules"] = {"alu8_slice_core": d["modules"]["alu8_slice_core"]}
json.dump(d, open(p, "w"))
'
nsvg build/alu8_slice_core_xilinx.json -o build/alu8_slice_core_xilinx.svg

# 4. axi_alu8_slice (Top-Level: Registerbank, Mux Kern/BIST, Event-Log)
yosys -q -p "
  read_verilog -I rtl $CORE rtl/alu8_ref.v rtl/alu_selftest.v rtl/evt_detect.v ../common/rtl/evt_log.v rtl/axi_alu8_slice.v;
  prep -top axi_alu8_slice;
  opt_clean;
  write_json build/axi_alu8_slice_rtl.json
"
python3 -c '
import json
p = "build/axi_alu8_slice_rtl.json"
d = json.load(open(p))
d["modules"] = {"axi_alu8_slice": d["modules"]["axi_alu8_slice"]}
json.dump(d, open(p, "w"))
'
nsvg build/axi_alu8_slice_rtl.json -o docs/schematics/axi_alu8_slice_rtl.svg

ls -lh docs/schematics/*.svg build/alu8_slice_core_xilinx.svg
