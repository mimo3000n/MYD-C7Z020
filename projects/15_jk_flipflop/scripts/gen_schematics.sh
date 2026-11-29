#!/usr/bin/env bash
set -euo pipefail

PROJ_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$PROJ_DIR"
mkdir -p docs/schematics out

add_white_bg() {
    local svg="$1"
    perl -0777 -i -pe 's/(<svg\b[^>]*>)/$1\n  <rect id="svg-bg" width="100%" height="100%" fill="#ffffff"\/>/s unless /id="svg-bg"/' "$svg"
}

echo "[1/3] jk_flipflop_core (RTL)..."
yosys -q -p "read_verilog rtl/jk_flipflop_core.v; hierarchy -check -top jk_flipflop_core; proc; opt; clean; write_json out/jk_flipflop_core_rtl.json"
netlistsvg out/jk_flipflop_core_rtl.json -o docs/schematics/jk_flipflop_core_rtl.svg
add_white_bg docs/schematics/jk_flipflop_core_rtl.svg

echo "[2/3] jk_flipflop_core (Xilinx 7-Series Primitives)..."
yosys -q -p "read_verilog rtl/jk_flipflop_core.v; synth_xilinx -family xc7 -top jk_flipflop_core; hierarchy -top jk_flipflop_core -purge_lib; clean; write_json out/jk_flipflop_core_xilinx.json"
netlistsvg out/jk_flipflop_core_xilinx.json -o docs/schematics/jk_flipflop_core_xilinx.svg
add_white_bg docs/schematics/jk_flipflop_core_xilinx.svg

echo "[3/3] axi_jk_flipflop (RTL Wrapper)..."
yosys -q -p "read_verilog rtl/jk_flipflop_core.v rtl/axi_jk_flipflop.v; hierarchy -check -top axi_jk_flipflop; proc; opt; clean; write_json out/axi_jk_flipflop_rtl.json"
netlistsvg out/axi_jk_flipflop_rtl.json -o docs/schematics/axi_jk_flipflop_rtl.svg
add_white_bg docs/schematics/axi_jk_flipflop_rtl.svg

ls -lh docs/schematics/*.svg
