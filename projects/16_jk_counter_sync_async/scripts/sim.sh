#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

echo "[SIM] Compiling RTL + Testbench with Icarus Verilog..."
iverilog -g2012 -Wall -o tb_jk_counter.vvp \
    rtl/jk_flipflop_core.v \
    rtl/jk_counter_sync.v \
    rtl/jk_counter_async.v \
    rtl/axi_jk_counter.v \
    tb/tb_jk_counter.v

echo "[SIM] Running simulation..."
vvp tb_jk_counter.vvp

rm -f tb_jk_counter.vvp
echo "[SIM] Done. Waveform: tb_jk_counter.vcd"
