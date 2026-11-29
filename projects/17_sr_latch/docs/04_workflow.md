# 17_sr_latch — Workflow

1. **Simulation:** `./scripts/sim.sh` (`iverilog -Wall -g2012` + `vvp` auf `tb/tb_sr_latch.v`).
2. **Schaltpläne:** `./scripts/gen_schematics.sh` (Yosys + `netlistsvg` -> `docs/schematics/*.svg`).
3. **Vivado & Bootgen:** `./scripts/build.sh` (synct nach `/mnt/d/vivado_builds/17_sr_latch`, startet `vivado.bat` und `bootgen.bat` via `cmd.exe /c`; `--sw-only` überspringt den FPGA-Build).
4. **Deploy:** `./scripts/deploy.sh` (überträgt `build/sr_latch.bit.bin` nach `/lib/firmware/sr_latch.bit.bin`, programmiert `fpga0`, kopiert SW/UI nach `/root/17_sr_latch`, beendet alte Port-8080-Prozesse, startet `sr_latch_web.py` entkoppelt via `ssh -n` und prüft `/api/status`; `--no-fpga` nur für SW/UI).
5. **Git (`grepo`):** Nach `/home/mimo3000n/git/MYD-C7Z020/projects/17_sr_latch/` spiegeln, `grepo add --sparse`, `grepo commit`, `grepo pull --rebase` und `grepo push`.
