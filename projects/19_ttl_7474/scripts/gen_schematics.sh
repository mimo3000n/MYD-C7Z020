#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p docs/schematics build

# 1. ttl_7474_core (RTL-Struktur)
yosys -q -p "
  read_verilog rtl/ttl7474_nand.v rtl/ttl7474_beh.v rtl/ttl_7474_core.v rtl/evt_detect.v ../common/rtl/evt_log.v;
  prep -top ttl_7474_core;
  opt_clean;
  write_json build/ttl_7474_core_rtl.json
"
netlistsvg build/ttl_7474_core_rtl.json -o docs/schematics/ttl_7474_core_rtl.svg

# 6-NAND-Gattermodell einzeln (klein, gut lesbar)
yosys -q -p "read_verilog rtl/ttl7474_nand.v; prep -top ttl7474_nand; write_json build/ttl7474_nand_rtl.json"
netlistsvg build/ttl7474_nand_rtl.json -o docs/schematics/ttl7474_nand_rtl.svg

# 2. ttl_7474_core (Xilinx 7-Series Technologie-Mapping, nur lokal in build/)
yosys -q -p "
  read_verilog rtl/ttl7474_nand.v rtl/ttl7474_beh.v rtl/ttl_7474_core.v rtl/evt_detect.v ../common/rtl/evt_log.v;
  synth_xilinx -family xc7 -top ttl_7474_core;
  opt_clean;
  write_json build/ttl_7474_core_xilinx.json
"
python3 -c '
import json
p = "build/ttl_7474_core_xilinx.json"
d = json.load(open(p))
d["modules"] = {"ttl_7474_core": d["modules"]["ttl_7474_core"]}
json.dump(d, open(p, "w"))
'
netlistsvg build/ttl_7474_core_xilinx.json -o build/ttl_7474_core_xilinx.svg || echo "WARN: Xilinx-Schaltbild uebersprungen (netlistsvg-Rekursion)"

# 3. axi_ttl_7474 (Top-Level inkl. AXI4-Lite)
yosys -q -p "
  read_verilog -I rtl rtl/ttl7474_nand.v rtl/ttl7474_beh.v rtl/ttl_7474_core.v rtl/evt_detect.v ../common/rtl/evt_log.v rtl/axi_ttl_7474.v;
  prep -top axi_ttl_7474;
  opt_clean;
  write_json build/axi_ttl_7474_rtl.json
"
node --stack-size=6000 "$(npm root -g)/netlistsvg/bin/netlistsvg.js" build/axi_ttl_7474_rtl.json -o docs/schematics/axi_ttl_7474_rtl.svg || echo "WARN: AXI-Schaltbild uebersprungen (netlistsvg-Rekursion)"

ls -lh docs/schematics/*.svg build/ttl_7474_core_xilinx.svg
