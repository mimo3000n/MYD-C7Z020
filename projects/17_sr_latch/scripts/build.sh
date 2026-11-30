#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

SW_ONLY=0
if [[ "${1:-}" == "--sw-only" ]]; then
    SW_ONLY=1
fi

WIN_BUILD_WSL="/mnt/d/vivado_builds/17_sr_latch"
WIN_BUILD_DOS='D:\vivado_builds\17_sr_latch'
VIVADO_BAT='D:\AMDDesignTools\2026.2\Vivado\bin\vivado.bat'
BOOTGEN_BAT='D:\AMDDesignTools\2026.2\Vivado\bin\bootgen.bat'

mkdir -p build

if [[ $SW_ONLY -eq 0 ]]; then
    echo ">>> Synchronisiere RTL & Vivado-Skripte nach ${WIN_BUILD_WSL} ..."
    mkdir -p "${WIN_BUILD_WSL}/rtl" "${WIN_BUILD_WSL}/vivado" "${WIN_BUILD_WSL}/out"
    cp -f rtl/*.v rtl/*.vh "${WIN_BUILD_WSL}/rtl/"
    cp -f vivado/build.tcl vivado/myir_ps7_preset.tcl vivado/constraints.xdc vivado/sr_latch.bif "${WIN_BUILD_WSL}/vivado/"

    echo ">>> Starte Vivado 2026.2 Batch-Build via cmd.exe ..."
    cmd.exe /c "cd /d ${WIN_BUILD_DOS} && ${VIVADO_BAT} -mode batch -source vivado\build.tcl -nojournal -log out\vivado.log"

    echo ">>> Erzeuge sr_latch.bit.bin via bootgen.bat ..."
    cmd.exe /c "cd /d ${WIN_BUILD_DOS} && ${BOOTGEN_BAT} -image vivado\sr_latch.bif -arch zynq -process_bitstream bin -w on"

    cp -f "${WIN_BUILD_WSL}/out/system_wrapper.bit.bin" build/sr_latch.bit.bin
    cp -f "${WIN_BUILD_WSL}/out/timing_summary.rpt" build/timing_summary.rpt
    cp -f "${WIN_BUILD_WSL}/out/utilization.rpt" build/utilization.rpt

    echo ">>> Timing & Utilization Auszug:"
    grep -A 4 "WNS(ns)" build/timing_summary.rpt || true
    grep -E "Slice LUTs|Slice Registers|Block RAM Tile" build/utilization.rpt | head -n 5 || true
    ls -lh build/sr_latch.bit.bin
else
    echo ">>> --sw-only: ueberspringe Vivado/Bootgen."
fi

echo ">>> Build abgeschlossen."
