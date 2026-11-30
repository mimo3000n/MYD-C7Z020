# 17_sr_latch — SR-Latch auf MYD-C7Z020-V2 (Zynq-7020)

Synthetisierbares SR-Latch (`NOR`, `NAND`, `Gated SR`) mit Race-Condition-Analyse, Entprell-Demo, AXI4-Lite-Interface (`0x43C00000`) und `100dvh`-Web-Dashboard auf `http://192.168.50.2:8080`.

## Verifikation & Benchmarks

- **Simulation (`./scripts/sim.sh`):** `33/33` RTL-Checks bestanden (`0` Fehler).
- **SW/UI-Tests (`./scripts/test_sw.sh`):** Python-, REST-API- und Node-UI-Checks bestanden (`0` Fehler).
- **Vivado 2026.2 (`100 MHz`, `xc7z020clg400-1`):** `WNS = +4.294 ns`, `TNS = 0.000 ns`, `628` Slice LUTs (`1.18%`), `680` Slice Registers (`0.64%`), `0` BRAM.
- **Live-Target (`192.168.50.2:8080`):** Bitstream programmiert, `sr_latch_web.py` aktiv, `/api/status` liefert `0x17010003` + `USR_ACCESSE2`-Build-Zeitstempel (`0x1C`).

## Befehle

~~~bash
./scripts/sim.sh              # Icarus Verilog Testbench (33/33 Checks)
./scripts/test_sw.sh          # Backend-, API- & Node-UI-Tests
./scripts/gen_schematics.sh   # Yosys + netlistsvg SVGs
./scripts/build.sh            # Vivado 2026.2 + Bootgen
./scripts/build.sh --sw-only  # Nur SW/UI ohne Vivado
./scripts/deploy.sh           # Bitstream + SW deployen & starten
./scripts/deploy.sh --no-fpga # Nur SW/UI deployen & neu starten
./scripts/bump_version.sh sw    # SW-Version erhoehen (hw fuer RTL/Bitstream)
~~~
