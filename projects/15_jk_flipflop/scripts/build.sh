#!/usr/bin/env bash
set -euo pipefail

PROJ_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WIN_BUILD_WSL="/mnt/d/vivado_builds/15_jk_flipflop"
SW_ONLY=0

for arg in "$@"; do
    case "$arg" in
        --sw-only) SW_ONLY=1 ;;
        *) echo "Unbekannte Option: $arg" >&2; exit 1 ;;
    esac
done

mkdir -p "$PROJ_DIR/out"

echo "[1/4] JS Syntax-Check & UI-Bundling..."
cp "$PROJ_DIR/sw/web_ui/dashboard.js.in" /tmp/jk_dashboard_check.js
node --check /tmp/jk_dashboard_check.js
rm -f /tmp/jk_dashboard_check.js
python3 "$PROJ_DIR/scripts/bundle_ui.py" "$PROJ_DIR"

echo "[2/4] Cross-Compile ARMv7 C-Webserver..."
arm-linux-gnueabihf-gcc -O2 -Wall -Wextra -static \
    -I"$PROJ_DIR/out" \
    -o "$PROJ_DIR/out/jk_ff_web" \
    "$PROJ_DIR/sw/jk_ff_web.c"
ls -lh "$PROJ_DIR/out/jk_ff_web"

if [ "$SW_ONLY" -eq 1 ]; then
    echo "=== SW-ONLY BUILD COMPLETE ==="
    exit 0
fi

echo "[3/4] Sync nach $WIN_BUILD_WSL & Vivado 2026.2 Batch-Build..."
mkdir -p "$WIN_BUILD_WSL"/{rtl,vivado,out}
cp -f "$PROJ_DIR"/rtl/*.v "$WIN_BUILD_WSL/rtl/"
cp -f "$PROJ_DIR"/vivado/*.tcl "$WIN_BUILD_WSL/vivado/"

cat <<'BAT' > "$WIN_BUILD_WSL/run_vivado.bat"
@echo off
cd /d D:\vivado_builds\15_jk_flipflop
call D:\AMDDesignTools\2026.2\Vivado\bin\vivado.bat -mode batch -source vivado\build.tcl -notrace
exit /b %ERRORLEVEL%
BAT

cat <<'BIF' > "$WIN_BUILD_WSL/jk_flipflop.bif"
all:
{
    out\system_wrapper.bit
}
BIF

cat <<'BAT' > "$WIN_BUILD_WSL/run_bootgen.bat"
@echo off
cd /d D:\vivado_builds\15_jk_flipflop
call D:\AMDDesignTools\2026.2\Vivado\bin\bootgen.bat -image jk_flipflop.bif -arch zynq -process_bitstream bin -w
if errorlevel 1 exit /b 1
if exist out\system_wrapper.bit.bin copy /Y out\system_wrapper.bit.bin out\jk_flipflop.bit.bin
exit /b %ERRORLEVEL%
BAT

(
    cd "$WIN_BUILD_WSL"
    # Altstand entfernen: bricht Vivado ab, bleibt kein altes Bitstream fuer deploy.sh liegen
    rm -f out/system_wrapper.bit out/system_wrapper.bit.bin out/jk_flipflop.bit.bin \
          "$PROJ_DIR/out/system_wrapper.bit" "$PROJ_DIR/out/jk_flipflop.bit.bin"
    cmd.exe /c run_vivado.bat
    cmd.exe /c run_bootgen.bat
)

echo "[4/4] Artefakte nach $PROJ_DIR/out/ kopieren..."
cp -f "$WIN_BUILD_WSL/out/system_wrapper.bit" "$PROJ_DIR/out/"
cp -f "$WIN_BUILD_WSL/out/jk_flipflop.bit.bin" "$PROJ_DIR/out/"
cp -f "$WIN_BUILD_WSL/out/system.xsa" "$PROJ_DIR/out/"
cp -f "$WIN_BUILD_WSL/out/timing_summary.rpt" "$PROJ_DIR/out/"
cp -f "$WIN_BUILD_WSL/out/utilization.rpt" "$PROJ_DIR/out/"

ls -lh "$PROJ_DIR/out/jk_flipflop.bit.bin" "$PROJ_DIR/out/jk_ff_web"
echo "=== FULL BUILD COMPLETE ==="
