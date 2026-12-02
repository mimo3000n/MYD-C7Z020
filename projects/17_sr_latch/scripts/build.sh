#!/usr/bin/env bash
set -euo pipefail
PROJ_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# RTL_CHECKSUM_GUARD
check_rtl_version_guard() {
  case " $* " in *" --sw-only "*) return 0 ;; esac
  python3 - "$PROJ_DIR" "$1" <<'PY'
import glob, hashlib, pathlib, sys
root, mode = pathlib.Path(sys.argv[1]), sys.argv[2]
ver = dict(l.split("=", 1) for l in (root / "VERSION").read_text().splitlines() if "=" in l)
hw = (int(ver["HW_PROJ"]), int(ver["HW_MAJOR"]), int(ver["HW_PATCH"]))
h = hashlib.sha256()
for f in sorted(glob.glob(str(root / "rtl/*.v"))) + [str(root.parent / "common/rtl/evt_log.v")]:
    pf = pathlib.Path(f); h.update(pf.name.encode()); h.update(pf.read_bytes())
sha, sf = h.hexdigest(), root / ".rtl_sha256"
if mode == "write" or not sf.exists():
    sf.write_text(f"RTL_SHA256={sha}\nHW_VER={hw[0]}.{hw[1]}.{hw[2]}\n")
    if mode == "check": print(f"INFO: RTL-Prüfsumme initialisiert ({sha[:12]} @ HW {hw[0]}.{hw[1]}.{hw[2]})")
    sys.exit(0)
prev = dict(l.split("=", 1) for l in sf.read_text().splitlines() if "=" in l)
phw = tuple(int(x) for x in prev.get("HW_VER", "0.0.0").split("."))
if sha != prev.get("RTL_SHA256") and hw[:2] == phw[:2] and hw[2] <= phw[2]:
    print(f"FEHLER: rtl/*.v wurde geändert, aber HW_PATCH nicht erhöht (aktuell HW {hw[0]}.{hw[1]}.{hw[2]}).")
    print("Bitte zuerst './scripts/bump_version.sh hw patch' ausführen.")
    sys.exit(1)
PY
}
check_rtl_version_guard check "$@"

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
    rm -f "${WIN_BUILD_WSL}/rtl/"*.v "${WIN_BUILD_WSL}/rtl/"*.vh
    cp -f rtl/*.v rtl/*.vh ../common/rtl/evt_log.v "${WIN_BUILD_WSL}/rtl/"
    cp -f vivado/build.tcl vivado/myir_ps7_preset.tcl vivado/constraints.xdc vivado/sr_latch.bif "${WIN_BUILD_WSL}/vivado/"

    # Altstand entfernen: bricht Vivado ab, bleibt kein altes Bitstream fuer deploy.sh liegen
    rm -f "${WIN_BUILD_WSL}/out/system_wrapper.bit" "${WIN_BUILD_WSL}/out/system_wrapper.bit.bin" build/sr_latch.bit.bin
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
check_rtl_version_guard write "$@"
