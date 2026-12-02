#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

PROJ_DIR="$(pwd)"
WIN_WSL="/mnt/d/vivado_builds/16_jk_counter_sync_async"
WIN_DOS='D:\vivado_builds\16_jk_counter_sync_async'
VIVADO_BAT='D:\AMDDesignTools\2026.2\Vivado\bin\vivado.bat'
BOOTGEN_BAT='D:\AMDDesignTools\2026.2\Vivado\bin\bootgen.bat'

SW_ONLY=0
for arg in "$@"; do
    case "$arg" in
        --sw-only) SW_ONLY=1 ;;
        *) echo "Unknown arg: $arg"; exit 1 ;;
    esac
done

mkdir -p out

if [[ "$SW_ONLY" -eq 0 ]]; then
    echo "[BUILD] Syncing RTL & Vivado scripts to $WIN_WSL..."
    mkdir -p "$WIN_WSL/rtl" "$WIN_WSL/vivado" "$WIN_WSL/out"
    cp -f rtl/*.v "$WIN_WSL/rtl/"
    cp -f vivado/* "$WIN_WSL/vivado/"

    # Altstand entfernen: bricht Vivado ab, bleibt kein altes Bitstream fuer deploy.sh liegen
    rm -f "$WIN_WSL/out/system_wrapper.bit" "$WIN_WSL/out/system_wrapper.bit.bin" \
          "$WIN_WSL/system_wrapper.bit.bin" out/system_wrapper.bit out/jk_counter.bit.bin
    echo "[BUILD] Running Vivado 2026.2 batch synthesis & implementation..."
    cmd.exe /c "cd /d ${WIN_DOS} && ${VIVADO_BAT} -mode batch -log vivado_build.log -nojournal -source vivado\build.tcl"

    echo "[BUILD] Running Bootgen (-arch zynq -process_bitstream bin)..."
    cmd.exe /c "cd /d ${WIN_DOS} && ${BOOTGEN_BAT} -image vivado\jk_counter.bif -arch zynq -process_bitstream bin -w on"

    cp -f "$WIN_WSL/out/system_wrapper.bit" out/system_wrapper.bit
    if [[ -f "$WIN_WSL/out/system_wrapper.bit.bin" ]]; then
        cp -f "$WIN_WSL/out/system_wrapper.bit.bin" out/jk_counter.bit.bin
    elif [[ -f "$WIN_WSL/system_wrapper.bit.bin" ]]; then
        cp -f "$WIN_WSL/system_wrapper.bit.bin" out/jk_counter.bit.bin
    else
        echo "[ERROR] Bootgen output system_wrapper.bit.bin not found!"
        exit 1
    fi
    cp -f "$WIN_WSL/out/timing_summary.rpt" out/timing_summary.rpt
    cp -f "$WIN_WSL/out/utilization.rpt"    out/utilization.rpt
    cp -f "$WIN_WSL/vivado_build.log"       out/vivado_build.log

    echo "[BUILD] Timing summary (WNS / WHS):"
    grep -A 4 "WNS(ns)" out/timing_summary.rpt | head -n 6 || true
    echo "[BUILD] Utilization summary:"
    grep -E "Slice LUTs\*?|Slice Registers|Block RAM Tile" out/utilization.rpt | head -n 6 || true
    ls -lh out/jk_counter.bit.bin
else
    echo "[BUILD] --sw-only: skipping Vivado & Bootgen."
fi

if [[ -f sw/jk_counter_web.py ]]; then
    python3 -m py_compile sw/jk_counter_web.py
    echo "[BUILD] Python syntax check OK."
fi
