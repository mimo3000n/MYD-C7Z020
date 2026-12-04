#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p docs/schematics build

# 1. cdc_ringosc_core (RTL-Struktur)
yosys -q -p "
  read_verilog -lib +/xilinx/cells_sim.v; read_verilog rtl/cdc_ringosc_core.v rtl/ro_ring.v rtl/evt_detect.v ../common/rtl/evt_log.v;
  prep -top cdc_ringosc_core;
  opt_clean;
  write_json build/cdc_ringosc_core_rtl.json
"
netlistsvg build/cdc_ringosc_core_rtl.json -o docs/schematics/cdc_ringosc_core_rtl.svg

# 2. cdc_ringosc_core (Xilinx 7-Series Technologie-Mapping, nur lokal in build/)
yosys -q -p "
  read_verilog -lib +/xilinx/cells_sim.v; read_verilog rtl/cdc_ringosc_core.v rtl/ro_ring.v rtl/evt_detect.v ../common/rtl/evt_log.v;
  synth_xilinx -family xc7 -top cdc_ringosc_core;
  opt_clean;
  write_json build/cdc_ringosc_core_xilinx.json
"
python3 -c '
import json
p = "build/cdc_ringosc_core_xilinx.json"
d = json.load(open(p))
d["modules"] = {"cdc_ringosc_core": d["modules"]["cdc_ringosc_core"]}
json.dump(d, open(p, "w"))
'
netlistsvg build/cdc_ringosc_core_xilinx.json -o build/cdc_ringosc_core_xilinx.svg

# 3. axi_cdc_ringosc (Top-Level inkl. AXI4-Lite)
yosys -q -p "
  read_verilog -lib +/xilinx/cells_sim.v; read_verilog -lib rtl/heater.v; read_verilog -I rtl rtl/cdc_ringosc_core.v rtl/ro_ring.v rtl/evt_detect.v ../common/rtl/evt_log.v rtl/axi_cdc_ringosc.v;
  prep -top axi_cdc_ringosc;
  opt_clean;
  write_json build/axi_cdc_ringosc_rtl.json
"
netlistsvg build/axi_cdc_ringosc_rtl.json -o docs/schematics/axi_cdc_ringosc_rtl.svg

ls -lh docs/schematics/*.svg build/cdc_ringosc_core_xilinx.svg
