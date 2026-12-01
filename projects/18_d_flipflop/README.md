# 18_d_flipflop — D-Latch, Master-Slave & D-Flipflop (MYD-C7Z020-V2)

Interaktives FPGA-Projekt auf dem **MYIR MYD-C7Z020-V2** (`xc7z020clg400-1`, 100 MHz `FCLK_CLK0`, AXI4-Lite an `0x43C00000`): vom pegelgesteuerten D-Latch über das Master-Slave-Flipflop aus zwei Latches bis zum FDRE/FDCE der 7-Series, mit Setup-/Hold-Modell, Hardware-Event-Log (`common/rtl/evt_log.v`) und Web-Dashboard (`http://192.168.50.2:8080`).

![Dashboard mit Stimulus-Sweep](docs/images/05_18_d_flipflop.png)

## Verifizierte Kennzahlen (`HW 0x18010001` / `SW v0.2.3`, Vivado 2026.2)

Build `2026-12-01 18:31:37` (`USR_ACCESSE2` = `0x0E3527E5`).

| Metrik | Wert | Details |
| :--- | :---: | :--- |
| **Takt (`clk_fpga_0`)** | `100.000 MHz` (`10.000 ns`) | |
| **Timing (Setup)** | `WNS = +3.480 ns`, `TNS = 0.000 ns` | `0 / 2635` failing endpoints |
| **Timing (Hold)** | `WHS = +0.035 ns`, `THS = 0.000 ns` | `0 / 2635` failing endpoints |
| **Pulse Width** | `WPWS = +3.750 ns`, `TPWS = 0.000 ns` | `0 / 968` failing endpoints |
| **Slice LUTs** | `697 / 53200` (`1.31 %`) | davon `140` LUTRAM (`20x RAM64M`, Event-FIFO) |
| **Slice Registers** | `823 / 106400` (`0.77 %`) | `781` FDRE, `41` FDSE, **`1` FDCE** (nur `q_fdce`) |
| **Synthese** | `0` Critical Warnings, keine Latches | Warnungen nur aus dem Block-Design (`proc_sys_reset`, Interconnect) |
| **Simulation** | `28/28` (`tb_d_flipflop`), `20/20` (`tb_axi_d_flipflop`) | `83141/83141` (`tb_evt_log`), `test_sw.sh` grün |

## Modi

| Modus | Aufbau | Kernaussage |
| :---: | :--- | :--- |
| 0 | D-Latch | transparent bei EN=1, hält bei EN=0, Prellen läuft durch |
| 1 | Master-Slave aus zwei Latches | Master transparent bei CLK=0, Slave übernimmt an der steigenden Flanke |
| 2 | FDRE | lädt nur an der Flanke mit CE=1; synchroner Reset hat Vorrang vor CE |
| 3 | FDRE vs. FDCE | synchroner Reset wartet auf die Flanke, asynchroner Clear wirkt sofort |

## Dokumentation

- [01 — Allgemeine Beschreibung](docs/01_allgemeine_beschreibung.md)
- [02 — Verilog Deep Dive & AXI4-Lite Register-Map](docs/02_verilog_deep_dive.md)
- [03 — Web-Dashboard & REST-API](docs/03_web_dashboard.md) (mit Screenshots)
- [04 — Build-, Deploy- & Test-Workflow](docs/04_workflow.md)
- [Bildliste](docs/images/README.md) · [RTL-Schematics](docs/schematics/)

## Bekannte Grenzen

- Setup-/Hold-Verletzungen sind ein **Modell** in Takten zu 10 ns, keine echte Metastabilität. Auslösen lassen sie sich über den Stimulus-Generator (`REG_STIM`, ab HW `0x1802_0000`), nicht über einzelne Klicks im Browser. Während eines Prell-Bursts hat das prellende D Vorrang vor dem Stimulus.
- Der 2-FF-Synchronisierer sieht keine echt asynchrone Quelle: alle Eingänge kommen aus AXI-Registern im selben 100-MHz-Takt. `cdc_cnt` zählt Eingangswechsel am Synchronisierer.
