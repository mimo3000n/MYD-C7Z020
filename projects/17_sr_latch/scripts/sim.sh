#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build

iverilog -Wall -g2012 -I rtl -o build/tb_sr_latch.vvp \
    rtl/sr_latch_core.v rtl/evt_detect.v ../common/rtl/evt_log.v \
    rtl/axi_sr_latch.v \
    tb/tb_sr_latch.v

vvp build/tb_sr_latch.vvp
