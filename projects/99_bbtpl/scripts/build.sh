#!/usr/bin/env bash
# build.sh - Vivado-Build unter Windows aus WSL; kopiert rtl/, vivado/ und common-Teile
# Aufruf: ./scripts/build.sh [--sw-only]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
COMMON_DIR="$(cd "$ROOT/../common" && pwd)"
NAME="bbtpl"
WIN_BUILD_WSL="/mnt/d/vivado_builds/99_bbtpl"
WIN_BUILD_DOS='D:\vivado_builds\99_bbtpl'
VIVADO_BAT='D:\AMDDesignTools\2026.2\Vivado\bin\vivado.bat'
BOOTGEN_BAT='D:\AMDDesignTools\2026.2\Vivado\bin\bootgen.bat'
OUT_DIR="$ROOT/build"

# rtl/ und vivado/ frisch: keine Altdateien, die build.tcl per glob mitnehmen wuerde
rm -rf "$WIN_BUILD_WSL/rtl" "$WIN_BUILD_WSL/vivado"
mkdir -p "$WIN_BUILD_WSL/rtl" "$WIN_BUILD_WSL/common_rtl" "$WIN_BUILD_WSL/common_vivado" "$WIN_BUILD_WSL/vivado" "$OUT_DIR"
cp -f "$ROOT"/rtl/*.v "$ROOT"/rtl/*.vh "$WIN_BUILD_WSL/rtl/"
cp -f "$ROOT"/vivado/*.tcl "$ROOT"/vivado/*.xdc "$ROOT"/vivado/*.bif "$WIN_BUILD_WSL/vivado/"
cp -f "$COMMON_DIR/rtl/evt_log.v" "$WIN_BUILD_WSL/common_rtl/"
cp -f "$COMMON_DIR/vivado/myir_ps7_preset.tcl" "$WIN_BUILD_WSL/common_vivado/"

find "$WIN_BUILD_WSL" -type f \( -name "*.v" -o -name "*.vh" -o -name "*.tcl" -o -name "*.xdc" -o -name "*.bif" \) -exec sed -i 's/\r$//' {} +

if [[ "${1:-}" != "--sw-only" ]]; then
    # Altstand entfernen: bricht Vivado an einem Check ab, bleibt kein altes .bit fuer deploy.sh
    rm -f "$WIN_BUILD_WSL/$NAME.bit" "$WIN_BUILD_WSL/$NAME.bit.bin" "$OUT_DIR/$NAME.bit" "$OUT_DIR/$NAME.bit.bin"
    cmd.exe /c "cd /d ${WIN_BUILD_DOS} && ${VIVADO_BAT} -mode batch -source vivado\\build.tcl"
    cmd.exe /c "cd /d ${WIN_BUILD_DOS} && ${BOOTGEN_BAT} -arch zynq -image vivado\\${NAME}.bif -process_bitstream bin -o ${NAME}.bit.bin -w"
    cp -f "$WIN_BUILD_WSL/$NAME.bit" "$WIN_BUILD_WSL/$NAME.bit.bin" "$OUT_DIR/"
    for r in timing_summary utilization utilization_hier; do
        [[ -f "$WIN_BUILD_WSL/$r.rpt" ]] && cp -f "$WIN_BUILD_WSL/$r.rpt" "$OUT_DIR/"
    done
    [[ -f "$WIN_BUILD_WSL/cells.rpt" ]] && cp -f "$WIN_BUILD_WSL/cells.rpt" "$OUT_DIR/"
    [[ -f "$WIN_BUILD_WSL/ffs.rpt" ]] && cp -f "$WIN_BUILD_WSL/ffs.rpt" "$OUT_DIR/"
    grep -h '^CHECK' "$WIN_BUILD_WSL/vivado.log" 2>/dev/null || true
fi

echo "Build script completed: $OUT_DIR"
