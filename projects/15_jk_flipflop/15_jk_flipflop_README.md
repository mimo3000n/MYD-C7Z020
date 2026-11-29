# 15_jk_flipflop – JK-Flip-Flop mit AXI4-Lite & Web-Analyzer

Ein synthetisierbares, flankengetriggertes **JK-Flip-Flop** mit Vorrang-`PRESET`/`CLEAR`, nachgebildetem verbotenem Zustand ($Q=\bar{Q}=1$) und drei Taktquellen – als AXI4-Lite-Peripheral an PetaLinux angebunden und live über ein Web-Dashboard steuer- und analysierbar.

| Eigenschaft | Wert |
| :--- | :--- |
| Board | MYIR MYD-C7Z020-V2 (`xc7z020clg400-1`) |
| PL-Takt | `FCLK_CLK0` = 100 MHz (Single-Clock-Design, `clk_ce` statt Gated Clock) |
| AXI4-Lite-Slave | `M_AXI_GP0` @ `0x43C00000` (4 KiB) |
| Hardware-ID | `REG_VERSION` = `0x15010001` |
| Timing | WNS +3,801 ns (f_max ≈ 161 MHz), 0 Hold-Verletzungen |
| Ressourcen | 537 LUTs, 636 Register (inkl. AXI-Interconnect), 0 BRAM |
| Testbench | 28/28 Checks bestanden |
| Toolchain | Vivado/Bootgen 2026.2 (Windows), Icarus/Yosys/netlistsvg (WSL2), PetaLinux 2026.2 |
| Dashboard | `http://192.168.50.2:8080` |

---

## 1. Dokumentation

| Dokument | Inhalt |
| :--- | :--- |
| [Allgemeine Beschreibung](docs/15_jk_flipflop_allgemeine_beschreibung_15_jk_flipflop.md) | Projektüberblick, Systemaufbau PS/PL, Architekturentscheidungen, Benchmarks |
| [Verilog-Kernmodul](docs/15_jk_flipflop_verilog_kernmodul_jk_flipflop_core_v.md) | `jk_flipflop_core.v`: Gleichung, `q_reg`/`qn_reg`, PRESET/CLEAR-Vorrang, Op-Codes |
| [AXI4-Lite-Wrapper](docs/15_jk_flipflop_axi4_lite_wrapper_v.md) | `axi_jk_flipflop.v`: Register-Map, W1P-Pulse, Taktquellen, `SIM_MODE` |
| [Icarus-Testbench](docs/15_jk_flipflop_icarus_testbench_tb_jk_flipflop_v.md) | `tb_jk_flipflop.v`: Teststrategie, 13 Sequenzen / 28 Checks |
| [Build-, Schematic- & Deploy-Workflow](docs/15_jk_flipflop_build_schematic_deploy_workflow.md) | Toolchain, Skripte Schritt für Schritt, Lessons Learned |
| [Web-Dashboard & Server](docs/15_jk_flipflop_web_dashboard_server_sw.md) | Python-/C-Backend, REST-API, UI-Komponenten |

## 2. Modul-Hierarchie

```text
axi_jk_flipflop        AXI4-Lite-Slave, Taktteiler, W1P-Pulse, Zähler
└── jk_flipflop_core   JK-Logik, PRESET/CLEAR-Vorrang, Vorschau, Ereignis-Pulse
```

## 3. Verzeichnisstruktur

```text
15_jk_flipflop/
├── 15_jk_flipflop_README.md   ← diese Datei
├── docs/                      6 Detail-Dokumente + schematics/
├── rtl/                       Verilog-Quellen
├── tb/                        Icarus-Testbench
├── vivado/                    Batch-Build + PS7-Preset
├── scripts/                   sim / schematics / bundle / build / deploy
└── sw/                        Python- & C-Webserver + Web-UI-Quellen
```

Nicht im Repo (per `.gitignore`): `out/` (Bitstream, `.xsa`, Reports, `ui_assets/`, `web_ui_bundle.h`, VCD).

## 4. Dateien

### RTL – [`rtl/`](rtl/)

| Datei | Inhalt |
| :--- | :--- |
| [jk_flipflop_core.v](rtl/jk_flipflop_core.v) | JK-Kern: $Q_{n+1} = J\bar{Q} + \bar{K}Q$, Vorrang PRESET/CLEAR, INVALID-Auflösung, `next_op`-Vorschau, 1-Takt-Pulse |
| [axi_jk_flipflop.v](rtl/axi_jk_flipflop.v) | AXI4-Lite-Wrapper: 7 Register, Auto-Takt 0,5–5 Hz, Step, Manual-CLK → `clk_ce`, `clk_cnt`/`toggle_cnt`/`event_seq` |

### Testbench – [`tb/`](tb/)

| Datei | Inhalt |
| :--- | :--- |
| [tb_jk_flipflop.v](tb/tb_jk_flipflop.v) | Selbstprüfend über echte AXI4-Lite-Transaktionen, `SIM_MODE=1`, Ausgabe `TB PASS: 28/28` |

### Vivado – [`vivado/`](vivado/)

| Datei | Inhalt |
| :--- | :--- |
| [build.tcl](vivado/build.tcl) | Batch-Flow: Projekt, Block Design (`ps7` + `axi_jk_flipflop_0` @ `0x43C00000`), Synthese, P&R, Bitstream, `system.xsa`, Reports |
| [myir_ps7_preset.tcl](vivado/myir_ps7_preset.tcl) | PS7-Board-Preset MYD-C7Z020-V2 (DDR3, UART1, Ethernet, SD0) – Zelle muss `ps7` heißen |

### Skripte – [`scripts/`](scripts/)

| Datei | Inhalt |
| :--- | :--- |
| [sim.sh](scripts/sim.sh) | Icarus-Simulation (`iverilog -g2012 -Wall`) → `out/jk_flipflop.vcd` |
| [gen_schematics.sh](scripts/gen_schematics.sh) | Yosys + netlistsvg → 3 SVGs unter `docs/schematics/` (weißer Hintergrund für GitHub-Dark-Mode) |
| [bundle_ui.py](scripts/bundle_ui.py) | `sw/web_ui/*.in` → `out/ui_assets/` (Python) und `out/web_ui_bundle.h` (C) |
| [build.sh](scripts/build.sh) | UI-Check, Cross-Compile, Vivado + Bootgen über `cmd.exe` → `out/jk_flipflop.bit.bin` (`--sw-only` möglich) |
| [deploy.sh](scripts/deploy.sh) | FPGA Manager laden, Server + UI übertragen und starten (`--no-fpga`, `--c` möglich) |

### Software – [`sw/`](sw/)

| Datei | Inhalt |
| :--- | :--- |
| [jk_ff_web.py](sw/jk_ff_web.py) | Standard-Backend: `ThreadingHTTPServer`, `/dev/mem`-mmap, REST `GET /api/status`, `POST /api/ctrl`, `POST /api/inputs` |
| [jk_ff_web.c](sw/jk_ff_web.c) | Optionales statisches ARMv7-Backend, UI eingebettet über `web_ui_bundle.h` |
| [web_ui/index.html.in](sw/web_ui/index.html.in) | Dashboard-Layout (100dvh, 2×2-Raster) |
| [web_ui/style.css.in](sw/web_ui/style.css.in) | Styles |
| [web_ui/dashboard.js.in](sw/web_ui/dashboard.js.in) | Polling, animiertes Schaltbild, Live-Wahrheitstabelle, Waveform |

### Schematics – [`docs/schematics/`](docs/schematics/)

| Datei | Inhalt |
| :--- | :--- |
| [jk_flipflop_core_rtl.svg](docs/schematics/jk_flipflop_core_rtl.svg) | JK-Kern, generische RTL-Gatterdarstellung |
| [jk_flipflop_core_xilinx.svg](docs/schematics/jk_flipflop_core_xilinx.svg) | JK-Kern, gemappt auf 7-Series-Primitives (LUT + FDRE) |
| [axi_jk_flipflop_rtl.svg](docs/schematics/axi_jk_flipflop_rtl.svg) | Kompletter AXI4-Lite-Wrapper |

## 5. Workflow

```bash
cd ~/FPGA/myd_c7z020_v2/15_jk_flipflop
./scripts/sim.sh              # 1. RTL-Simulation → TB PASS 28/28
./scripts/gen_schematics.sh   # 2. SVG-Schaltpläne
./scripts/build.sh            # 3. UI-Bundle, Cross-Compile, Vivado + Bootgen
./scripts/deploy.sh           # 4. FPGA laden + Server starten → http://192.168.50.2:8080
```

Schnelle UI-Iteration ohne FPGA-Neuladen: `./scripts/build.sh --sw-only && ./scripts/deploy.sh --no-fpga`

## 6. Register-Map (`0x43C00000`)

| Offset | Register | Zugriff | Inhalt |
| :--- | :--- | :---: | :--- |
| `0x00` | `REG_CTRL` | R/W | `enable`, `speed_sel[2:1]`, `step`¹, `soft_reset`¹, `clear_cnt`¹ |
| `0x04` | `REG_INPUTS` | R/W | `j`, `k`, `preset`, `clear`, `manual_clk` |
| `0x08` | `REG_STATUS` | R | `q`, `q_n`, `q_prev`, `clk_vis`, `invalid`, `toggled`, `last_op`, `next_op`, `q_next_preview`, `event_seq[31:16]` |
| `0x0C` | `REG_CLK_CNT` | R | ausgeführte CLK-Flanken |
| `0x10` | `REG_TOGGLE_CNT` | R | echte Zustandswechsel an Q |
| `0x14` | `REG_DIV_INFO` | R | Stand des 28-Bit-Taktteilers |
| `0x18` | `REG_VERSION` | R | `0x15010001` |

¹ Write-1-Pulse: wirkt genau einen Takt, liest immer 0. Details: [AXI4-Lite-Wrapper](docs/15_jk_flipflop_axi4_lite_wrapper_v.md).

## 7. Vorschau

![JK-Flip-Flop-Kern (RTL)](docs/schematics/jk_flipflop_core_rtl.svg)

7. [07 — JK-Flip-Flop Theorie, 4-NAND-Aufbau & Praxis](docs/15_jk_flipflop_theorie_nand_aufbau_praxis.md)
