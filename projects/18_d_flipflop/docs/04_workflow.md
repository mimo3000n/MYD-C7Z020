# 18_d_flipflop — Build-, Deploy- & Test-Workflow

Alle Befehle in WSL2 aus `~/FPGA/myd_c7z020_v2/18_d_flipflop` ausführen:

1. **Common-Tests & Simulation:**

    PW_VENV="/proc/no_venv" ../common/scripts/test_common.sh
    ../common/scripts/sim_common.sh
    ./scripts/sim.sh
    ./scripts/test_sw.sh

2. **Schematics (Yosys + netlistsvg):**

    ./scripts/gen_schematics.sh

3. **Vivado 2026.2 + Bootgen (100 MHz via cmd.exe /c):**

    ./scripts/build.sh

   Hinweis: `vivado/build.tcl` benötigt `CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ {100}` (sonst fällt Vivado auf 50 MHz zurück).

4. **Deployment auf MYD-C7Z020-V2 (`192.168.50.2:8080`):**

    ./scripts/deploy.sh
    ./scripts/deploy.sh --no-fpga

   Hintergrundstart erfolgt entkoppelt via `setsid` in einem separaten `ssh ... "sh -s"`-Block ohne SSH-Hänger.

5. **Screenshots (`--mock` oder `--live`):**

    ./scripts/make_screenshots.sh --mock
    ./scripts/make_screenshots.sh --live
