# 17_sr_latch — Allgemeine Beschreibung

Das Projekt **17_sr_latch** implementiert ein zustandsgesteuertes (pegelaktives) **SR-Latch** als AXI4-Lite-Peripheral (`0x43C00000`, 100 MHz `FCLK_CLK0`) auf dem **MYD-C7Z020-V2 (`xc7z020clg400-1`)** inklusive Web-Dashboard unter `http://192.168.50.2:8080`.

- **Modi:** `NOR` (Active-High, verbotener Zustand `Q=0, /Q=0`), `NAND` (Active-Low, verbotener Zustand `Q=1, /Q=1`) und `Gated SR` (4-NAND-Modell mit `EN`-Steuerung und `LOCKED`-Zustand).
- **Race-Condition:** Übergang aus dem verbotenen Zustand (`11->00` bei NOR, `00->11` bei NAND oder `EN 1->0` aus `INVALID`) setzt `race_flag`, erhöht `REG_RACE_CNT` und löst nach `race_policy` (`Q=0`, `Q=1` oder 16-Bit-LFSR) auf.
- **Prell-Demo:** 8-Schritt-Prellmuster (`1,0,1,0,1,1,1,0`) auf `S` oder `R` (125 ms/Schritt in HW, 4 Takte/Schritt im `SIM_MODE`) zur Veranschaulichung der Tasterentprellung.
- **Kennzahlen:** `28/28` Icarus-Testbench-Checks bestanden; Vivado 2026.2 bei 100 MHz mit `WNS = +3.772 ns`, `TNS = 0.000 ns`, `620` Slice LUTs (`1.17%`), `680` Slice Registers (`0.64%`) und `0` BRAM.
