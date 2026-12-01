# 18_d_flipflop — D-Latch, Master-Slave & D-Flip-Flop (MYD-C7Z020-V2)

Interaktives FPGA-Projekt auf dem **MYIR MYD-C7Z020-V2** (`xc7z020clg400-1`, 100 MHz `FCLK_CLK0`, AXI4-Lite an `0x43C00000`) mit Hardware-Event-Log (`common/rtl/evt_log.v`), Setup-/Hold-Überwachung, 2-stufigem CDC-Synchronisierer und Web-Dashboard (`http://192.168.50.2:8080`).

## Verifizierte Kennzahlen (`HW 0x18000001` / `SW v0.1.0`, Vivado 2026.2)

| Metrik | Wert | Details |
| :--- | :---: | :--- |
| **Takt (`clk_fpga_0`)** | `100.000 MHz` (`10.000 ns`) | `USR_ACCESSE2`: `2026-12-01 16:47:05` (`0x0E350BC5`) |
| **Timing (Setup)** | `WNS = +3.919 ns`, `TNS = 0.000 ns` | `0 / 2598` failing endpoints |
| **Timing (Hold)** | `WHS = +0.037 ns`, `THS = 0.000 ns` | `0 / 2598` failing endpoints |
| **Pulse Width** | `WPWS = +3.750 ns`, `TPWS = 0.000 ns` | `0 / 951` failing endpoints |
| **Slice LUTs** | `772 / 53200` (`1.45%`) | `632` Logic (`1.19%`), `140` LUTRAM (`0.80%`, `20x RAM64M`) |
| **Slice Registers (FFs)** | `806 / 106400` (`0.76%`) | `0 / 140` Block RAM (`0.00%`) |
| **Simulation & Tests** | `11/11` (`tb_d_flipflop`), `83141/83141` (`tb_evt_log`) | `test_common.sh` & `test_sw.sh` grün |

## Dokumentation

- [01 — Allgemeine Beschreibung](docs/01_allgemeine_beschreibung.md)
- [02 — Verilog Deep Dive & AXI4-Lite Register-Map](docs/02_verilog_deep_dive.md)
- [03 — Web-Dashboard & REST-API](docs/03_web_dashboard.md)
- [04 — Build-, Deploy- & Test-Workflow](docs/04_workflow.md)
- [Live-Screenshots](docs/images/README.md) · [RTL-Schematics](docs/schematics/)
