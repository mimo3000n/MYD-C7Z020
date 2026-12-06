#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
COMMON_DIR="$(cd "$ROOT/../common" && pwd)"
WIN_BUILD_WSL="/mnt/d/vivado_builds/19_ttl_7474"
WIN_BUILD_DOS='D:\vivado_builds\19_ttl_7474'
VIVADO_BAT='D:\AMDDesignTools\2026.2\Vivado\bin\vivado.bat'
BOOTGEN_BAT='D:\AMDDesignTools\2026.2\Vivado\bin\bootgen.bat'
OUT_DIR="$ROOT/build"

mkdir -p "$WIN_BUILD_WSL/rtl" "$WIN_BUILD_WSL/common_rtl" "$WIN_BUILD_WSL/common_vivado" "$WIN_BUILD_WSL/vivado" "$OUT_DIR"

cp -f "$ROOT/rtl/version.vh" "$WIN_BUILD_WSL/rtl/"
cp -f "$ROOT/rtl/ttl7474_nand.v" "$WIN_BUILD_WSL/rtl/"
cp -f "$ROOT/rtl/ttl7474_beh.v" "$WIN_BUILD_WSL/rtl/"
cp -f "$ROOT/rtl/ttl_7474_core.v" "$WIN_BUILD_WSL/rtl/"
cp -f "$ROOT/rtl/evt_detect.v" "$WIN_BUILD_WSL/rtl/"
cp -f "$ROOT/rtl/axi_ttl_7474.v" "$WIN_BUILD_WSL/rtl/"
cp -f "$COMMON_DIR/rtl/evt_log.v" "$WIN_BUILD_WSL/common_rtl/"
cp -f "$COMMON_DIR/vivado/myir_ps7_preset.tcl" "$WIN_BUILD_WSL/common_vivado/"
cp -f "$ROOT/vivado/build.tcl" "$WIN_BUILD_WSL/vivado/"
cp -f "$ROOT/vivado/constraints.xdc" "$WIN_BUILD_WSL/vivado/"
cp -f "$ROOT/vivado/ttl_7474.bif" "$WIN_BUILD_WSL/vivado/"

find "$WIN_BUILD_WSL" -type f \( -name "*.v" -o -name "*.vh" -o -name "*.tcl" -o -name "*.xdc" -o -name "*.bif" \) -exec sed -i 's/\r$//' {} +

if [[ "${1:-}" != "--sw-only" ]]; then
    # Altstand entfernen: bricht Vivado ab (Timing/Latch/FDCE-Check), bleibt kein altes .bit fuer deploy.sh liegen
    rm -f "$WIN_BUILD_WSL/ttl_7474.bit" "$WIN_BUILD_WSL/ttl_7474.bit.bin" \
          "$OUT_DIR/ttl_7474.bit" "$OUT_DIR/ttl_7474.bit.bin"
    cmd.exe /c "cd /d ${WIN_BUILD_DOS} && ${VIVADO_BAT} -mode batch -source vivado\\build.tcl"
    cmd.exe /c "cd /d ${WIN_BUILD_DOS} && ${BOOTGEN_BAT} -arch zynq -image vivado\\ttl_7474.bif -process_bitstream bin -o ttl_7474.bit.bin -w"
    cp -f "$WIN_BUILD_WSL/ttl_7474.bit" "$OUT_DIR/ttl_7474.bit"
    cp -f "$WIN_BUILD_WSL/ttl_7474.bit.bin" "$OUT_DIR/ttl_7474.bit.bin"
    [[ -f "$WIN_BUILD_WSL/timing_summary.rpt" ]] && cp -f "$WIN_BUILD_WSL/timing_summary.rpt" "$OUT_DIR/"
    [[ -f "$WIN_BUILD_WSL/utilization.rpt" ]] && cp -f "$WIN_BUILD_WSL/utilization.rpt" "$OUT_DIR/"
fi

echo "Build script completed: $OUT_DIR"
