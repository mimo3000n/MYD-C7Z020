#!/usr/bin/env bash
set -euo pipefail

PROJ_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$PROJ_DIR"
mkdir -p out

iverilog -g2012 -Wall -o out/tb_jk_flipflop.vvp \
    rtl/jk_flipflop_core.v \
    rtl/axi_jk_flipflop.v \
    tb/tb_jk_flipflop.v

vvp out/tb_jk_flipflop.vvp
