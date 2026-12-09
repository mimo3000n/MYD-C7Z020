#!/usr/bin/env bash
# gen_schematics.sh - Schaltplaene mit Yosys + netlistsvg
#   docs/schematics/<kern>_rtl.svg   RTL-Struktur des Lernkerns (nur Top-Modul)
#   docs/schematics/axi_<name>_rtl.svg  Top-Level inkl. AXI4-Lite
#   build/<kern>_xilinx.svg          7-Series-Mapping (LUT/MUXF/CARRY), nur lokal
# netlistsvg braucht bei grossen Netzlisten mehr Stack (NODE_OPTIONS).
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p docs/schematics build
export NODE_OPTIONS="${NODE_OPTIONS:---stack-size=8000}"
CORE="bbtpl_core"
TOP="axi_bbtpl"
RTL="$(ls rtl/*.v | tr '\n' ' ') ../common/rtl/evt_log.v"

yosys -q -p "read_verilog -I rtl $RTL; prep -top $CORE; opt_clean; write_json build/${CORE}_rtl.json"
netlistsvg build/${CORE}_rtl.json -o docs/schematics/${CORE}_rtl.svg

yosys -q -p "read_verilog -I rtl $RTL; synth_xilinx -family xc7 -noiopad -top $CORE; opt_clean; write_json build/${CORE}_xilinx.json"
python3 - "$CORE" <<'PY'
import json, sys
core = sys.argv[1]
p = f"build/{core}_xilinx.json"
d = json.load(open(p))
d["modules"] = {core: d["modules"][core]}   # nur Top-Modul, sonst zeichnet netlistsvg die Zellbibliothek
json.dump(d, open(p, "w"))
PY
netlistsvg build/${CORE}_xilinx.json -o build/${CORE}_xilinx.svg

yosys -q -p "read_verilog -I rtl $RTL; prep -top $TOP; opt_clean; write_json build/${TOP}_rtl.json"
netlistsvg build/${TOP}_rtl.json -o docs/schematics/${TOP}_rtl.svg

yosys -q -p "read_verilog -I rtl $RTL; synth_xilinx -family xc7 -noiopad -top $CORE; tee -q -o build/${CORE}_stat.txt stat"
sed -n '/Number of cells/,/^ *$/p' build/${CORE}_stat.txt   # Yosys-Zellzahl (Vergleich mit cells.rpt)
ls -lh docs/schematics/*.svg build/${CORE}_xilinx.svg
