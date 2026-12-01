#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p docs/schematics build

# 1. d_flipflop_core (RTL-Struktur)
yosys -q -p "
  read_verilog rtl/d_flipflop_core.v rtl/evt_detect.v ../common/rtl/evt_log.v;
  prep -top d_flipflop_core;
  opt_clean;
  write_json build/d_flipflop_core_rtl.json
"
netlistsvg build/d_flipflop_core_rtl.json -o docs/schematics/d_flipflop_core_rtl.svg

# 2. d_flipflop_core (Xilinx 7-Series Technologie-Mapping, nur lokal in build/)
yosys -q -p "
  read_verilog rtl/d_flipflop_core.v rtl/evt_detect.v ../common/rtl/evt_log.v;
  synth_xilinx -family xc7 -top d_flipflop_core;
  opt_clean;
  write_json build/d_flipflop_core_xilinx.json
"
python3 -c '
import json
p = "build/d_flipflop_core_xilinx.json"
d = json.load(open(p))
d["modules"] = {"d_flipflop_core": d["modules"]["d_flipflop_core"]}
json.dump(d, open(p, "w"))
'
netlistsvg build/d_flipflop_core_xilinx.json -o build/d_flipflop_core_xilinx.svg

# 3. axi_d_flipflop (Top-Level inkl. AXI4-Lite)
yosys -q -p "
  read_verilog -I rtl rtl/d_flipflop_core.v rtl/evt_detect.v ../common/rtl/evt_log.v rtl/axi_d_flipflop.v;
  prep -top axi_d_flipflop;
  opt_clean;
  write_json build/axi_d_flipflop_rtl.json
"
netlistsvg build/axi_d_flipflop_rtl.json -o docs/schematics/axi_d_flipflop_rtl.svg

ls -lh docs/schematics/*.svg build/d_flipflop_core_xilinx.svg
