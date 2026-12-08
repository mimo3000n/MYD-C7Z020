#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
COMMON_DIR="$(cd "$ROOT/../common" && pwd)"
WIN_BUILD_WSL="/mnt/d/vivado_builds/21_alu8_slice"
WIN_BUILD_DOS='D:\vivado_builds\21_alu8_slice'
VIVADO_BAT='D:\AMDDesignTools\2026.2\Vivado\bin\vivado.bat'
BOOTGEN_BAT='D:\AMDDesignTools\2026.2\Vivado\bin\bootgen.bat'
OUT_DIR="$ROOT/build"

mkdir -p "$WIN_BUILD_WSL/rtl" "$WIN_BUILD_WSL/common_rtl" "$WIN_BUILD_WSL/common_vivado" "$WIN_BUILD_WSL/vivado" "$OUT_DIR"

cp -f "$ROOT/rtl/version.vh" "$WIN_BUILD_WSL/rtl/"
cp -f "$ROOT/rtl/alu4_slice.v" "$WIN_BUILD_WSL/rtl/"
cp -f "$ROOT/rtl/alu8_slice_core.v" "$WIN_BUILD_WSL/rtl/"
cp -f "$ROOT/rtl/alu8_ref.v" "$WIN_BUILD_WSL/rtl/"
cp -f "$ROOT/rtl/alu_selftest.v" "$WIN_BUILD_WSL/rtl/"
cp -f "$ROOT/rtl/evt_detect.v" "$WIN_BUILD_WSL/rtl/"
cp -f "$ROOT/rtl/axi_alu8_slice.v" "$WIN_BUILD_WSL/rtl/"
cp -f "$COMMON_DIR/rtl/evt_log.v" "$WIN_BUILD_WSL/common_rtl/"
cp -f "$COMMON_DIR/vivado/myir_ps7_preset.tcl" "$WIN_BUILD_WSL/common_vivado/"
cp -f "$ROOT/vivado/build.tcl" "$WIN_BUILD_WSL/vivado/"
cp -f "$ROOT/vivado/constraints.xdc" "$WIN_BUILD_WSL/vivado/"
cp -f "$ROOT/vivado/alu8_slice.bif" "$WIN_BUILD_WSL/vivado/"

find "$WIN_BUILD_WSL" -type f \( -name "*.v" -o -name "*.vh" -o -name "*.tcl" -o -name "*.xdc" -o -name "*.bif" \) -exec sed -i 's/\r$//' {} +

if [[ "${1:-}" != "--sw-only" ]]; then
    # Altstand entfernen: bricht Vivado ab (Timing/Latch/FDCE-Check), bleibt kein altes .bit fuer deploy.sh liegen
    rm -f "$WIN_BUILD_WSL/alu8_slice.bit" "$WIN_BUILD_WSL/alu8_slice.bit.bin" \
          "$OUT_DIR/alu8_slice.bit" "$OUT_DIR/alu8_slice.bit.bin"
    cmd.exe /c "cd /d ${WIN_BUILD_DOS} && ${VIVADO_BAT} -mode batch -source vivado\\build.tcl"
    cmd.exe /c "cd /d ${WIN_BUILD_DOS} && ${BOOTGEN_BAT} -arch zynq -image vivado\\alu8_slice.bif -process_bitstream bin -o alu8_slice.bit.bin -w"
    cp -f "$WIN_BUILD_WSL/alu8_slice.bit" "$OUT_DIR/alu8_slice.bit"
    cp -f "$WIN_BUILD_WSL/alu8_slice.bit.bin" "$OUT_DIR/alu8_slice.bit.bin"
    [[ -f "$WIN_BUILD_WSL/timing_summary.rpt" ]] && cp -f "$WIN_BUILD_WSL/timing_summary.rpt" "$OUT_DIR/"
    for r in utilization.rpt utilization_hier.rpt critical_paths.rpt; do
        [[ -f "$WIN_BUILD_WSL/$r" ]] && cp -f "$WIN_BUILD_WSL/$r" "$OUT_DIR/"
    done
fi

echo "Build script completed: $OUT_DIR"
