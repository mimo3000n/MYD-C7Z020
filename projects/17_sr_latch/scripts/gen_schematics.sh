#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p docs/schematics build

# 1. sr_latch_core (RTL-Struktur)
yosys -q -p "
  read_verilog rtl/sr_latch_core.v rtl/evt_detect.v ../common/rtl/evt_log.v;
  prep -top sr_latch_core;
  opt_clean;
  write_json build/sr_latch_core_rtl.json
"
netlistsvg build/sr_latch_core_rtl.json -o docs/schematics/sr_latch_core_rtl.svg

# 2. sr_latch_core (Xilinx 7-Series Technologie-Mapping)
yosys -q -p "
  read_verilog rtl/sr_latch_core.v rtl/evt_detect.v ../common/rtl/evt_log.v;
  synth_xilinx -family xc7 -top sr_latch_core;
  opt_clean;
  write_json build/sr_latch_core_xilinx.json
"
python3 -c '
import json
p = "build/sr_latch_core_xilinx.json"
d = json.load(open(p))
d["modules"] = {"sr_latch_core": d["modules"]["sr_latch_core"]}
json.dump(d, open(p, "w"))
'
netlistsvg build/sr_latch_core_xilinx.json -o build/sr_latch_core_xilinx.svg

# 3. axi_sr_latch (Top-Level inkl. AXI4-Lite)
yosys -q -p "
  read_verilog -I rtl rtl/sr_latch_core.v rtl/evt_detect.v ../common/rtl/evt_log.v rtl/axi_sr_latch.v;
  prep -top axi_sr_latch;
  opt_clean;
  write_json build/axi_sr_latch_rtl.json
"
netlistsvg build/axi_sr_latch_rtl.json -o docs/schematics/axi_sr_latch_rtl.svg

ls -lh docs/schematics/*.svg
