# 17_sr_latch — Allgemeine Projektbeschreibung & Theorie

## Ziel und Einordnung

Das Projekt **`17_sr_latch`** erweitert die FPGA- und Web-Analyse-Reihe auf dem **MYIR MYD-C7Z020-V2 (`xc7z020clg400-1`)** um das kleinste bistabile Speicherelement der Digitaltechnik: das **SR-Latch**. Im Gegensatz zum flankengesteuerten JK-Flip-Flop (`15_jk_flipflop`) ist ein SR-Latch **zustandsgesteuert (pegelaktiv)** – es übernimmt Änderungen an den Eingängen unmittelbar, solange die jeweilige Ansteuerbedingung bzw. das Enable-Signal aktiv ist.

Das Hardware-Design ist als 100-MHz-AXI4-Lite-Peripheral an Basisadresse `0x43C00000` an das Zynq-7020 Processing System (`ps7`) gekoppelt und wird über ein responsives `100dvh`-Web-Dashboard unter `http://192.168.50.2:8080` in Echtzeit gesteuert und analysiert.

## Unterstützte Latch-Topologien

| Modus | Typ | Steuerlogik | Haltezustand | Verbotener Zustand (`INVALID`) | Besonderheit |
| :---: | :--- | :--- | :---: | :---: | :--- |
| `0` | **NOR-SR-Latch** | Active-High (`S`, `R`) | `S=0, R=0` | `S=1, R=1` → `Q=0, /Q=0` | Klassische Grundform aus zwei kreuzgekoppelten NOR-Gattern |
| `1` | **NAND-SR-Latch** | Active-Low (`/S`, `/R`) | `/S=1, /R=1` | `/S=0, /R=0` → `Q=1, /Q=1` | Invertierte Eingangswirkung; Standard-Kern für Gated-Latches |
| `2` | **Gated-SR-Latch** | `EN`-freigegeben (4-NAND-Struktur) | `EN=0` (`LOCKED`) oder `EN=1, S=R=0` | `EN=1, S=1, R=1` → `Q=1, /Q=1` | Vorstufe zum D-Latch und Master-Slave-Flip-Flop; `EN: 1→0` aus `INVALID` erzeugt Race |

## Analyse-Schwerpunkte im Projekt

### 1. Verbotener Zustand & Race-Condition

Beim SR-Latch verletzt das gleichzeitige Aktivieren von Setzen und Rücksetzen die Komplementärbedingung (`Q = /Q`). Kritisch wird der **gleichzeitige Übergang aus dem verbotenen Zustand in den Haltezustand** (`11 → 00` bei NOR, `00 → 11` bei NAND oder `EN: 1 → 0` bei `S=R=1` im Gated-Modus):

- In realen Gattern entsteht ein **Wettlauf (Race-Condition)** zwischen den beiden Rückkopplungszweigen; minimale Laufzeitunterschiede bestimmen den Endzustand, im Grenzfall droht **Metastabilität**.
- In `17_sr_latch` löst das Registerbit `sim_release` diesen Übergang deterministisch innerhalb eines einzigen 100-MHz-Taktes aus, setzt `race_flag = 1`, inkrementiert `REG_RACE_CNT` und löst `Q`/`/Q` gemäß der wählbaren `race_policy` (`Q=0`, `Q=1` oder 16-Bit-LFSR) wieder komplementär auf.

### 2. Praxis-Einsatz: Tasterentprellung (SPDT)

Mechanische Schaltkontakte prellen beim Schließen über mehrere Millisekunden. Ein SR-Latch übernimmt bereits den ersten gültigen Kontaktimpuls und ignoriert alle nachfolgenden Prellunterbrechungen auf demselben Eingang, solange der Gegeneingang inaktiv bleibt.

- Über `bounce_trig` und `bounce_target` (`0=S`, `1=R`) speist die Hardware ein 8-Schritt-Prellmuster (`1, 0, 1, 0, 1, 1, 1, 0`, in Hardware 125 ms/Schritt = 1,0 s Gesamtdauer) ein.
- Im Web-Dashboard lassen sich der prellende Effektiv-Eingang (`s_eff` / `r_eff`) und das absolut ruhige Ausgangssignal `Q` direkt in der Waveform vergleichen.

## Verifizierte Hardware- und Simulations-Benchmarks

| Kategorie | Messwert / Ergebnis | Details |
| :--- | :--- | :--- |
| **Icarus Verilog (`./scripts/sim.sh`)** | `49 / 49` PASSED (`0` FAILED) | Alle 4 Modi (inkl. D-Latch), 3 Race-Policies, Prell-Demo `S`/`R`/`D`, Ereignis-Log (FIFO, Überlauf, POP/Clear), AXI-Register |
| **Timing @ 100 MHz (`clk_fpga_0`)** | `WNS = 3.800 ns`, `TNS = 0.000 ns` | `0 / 2537` failing endpoints; `WHS = +0.046 ns`, `WPWS = +3.750 ns` |
| **LUT-Auslastung (xc7z020clg400-1)** | `804 / 53200` (`1.51%`, `148` LUTRAM, `0` BRAM) | Inkl. `ps7_0_axi_periph` und `rst_ps7_100M` |
| **Flip-Flop-Auslastung** | `772 / 106400` (`0.73%`) | `0 / 140` Block RAM Tiles (`0.00%`) |
| **Bitstream (`build/sr_latch.bit.bin`)** | `3,9 MB` (`3951 KB`) | Vivado 2026.2 + Bootgen (`-arch zynq`) |
| **Live-Board (`192.168.50.2:8080`)** | Verifiziert (`REG_VERSION = 0x17020001, USR_ACCESSE2 @ 0x1C`) | Bitstream via `fpga_manager`, Python-Webserver aktiv |

## Projektstruktur

~~~text
17_sr_latch/
├── 17_sr_latch_README.md
├── VERSION                      # Zentrale HW- und SW-Version
├── rtl/
│   ├── sr_latch_core.v          # 100-MHz-Kern (NOR/NAND/Gated, Race, LFSR, Prellgenerator)
│   ├── version.vh               # Auto-generiert aus VERSION (SR_LATCH_HW_VERSION)
│   └── axi_sr_latch.v           # AXI4-Lite-Slave (0x43C00000, Offsets 0x00..0x18)
├── tb/
│   └── tb_sr_latch.v            # Automatisierte AXI4-Lite-Testbench (28 Checks)
├── vivado/
│   ├── build.tcl                # Vivado 2026.2 Batch-Skript (Block-Design + Bitstream)
│   ├── myir_ps7_preset.tcl      # Board-Preset für MYD-C7Z020-V2 (PS7-Zellname: ps7)
│   ├── constraints.xdc          # BITSTREAM.CONFIG.USR_ACCESS TIMESTAMP
│   └── sr_latch.bif             # Zynq-7000 Bootgen-Konfiguration
├── sw/
│   ├── sr_latch_web.py          # ReusableThreadingHTTPServer + EventPoller + /dev/mem mmap-Treiber
│   └── web_ui/                  # 100dvh 2x2 Analyse-Frontend (index.html, style.css, app.js)
├── scripts/
│   ├── sim.sh                   # Icarus-Simulation
│   ├── gen_schematics.sh        # Yosys + netlistsvg Schaltpläne
│   ├── build.sh                 # Vivado + Bootgen via cmd.exe (--sw-only unterstützt)
│   ├── bump_version.sh          # Zweigleisiger HW/SW-Version-Bump
│   └── deploy.sh                # FPGA-Programmierung & Webserver-Deploy (--no-fpga unterstützt)
└── docs/
    ├── 01_allgemeine_beschreibung.md
    ├── 02_verilog_deep_dive.md
    ├── 03_web_dashboard.md
    ├── 04_workflow.md
    └── schematics/              # sr_latch_core_rtl.svg, sr_latch_core_xilinx.svg, axi_sr_latch_rtl.svg
~~~
