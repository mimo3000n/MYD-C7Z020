# Architektur & AXI4-Lite Register-Map (`17_sr_latch`)

## Überblick

Das Projekt `17_sr_latch` implementiert ein zustandsgesteuertes **SR-Latch** als AXI4-Lite-Peripheral an Basisadresse `0x43C00000` auf dem **MYD-C7Z020-V2 (`xc7z020clg400-1`)** mit 100 MHz Systemtakt (`FCLK_CLK0`).

- **Core (`rtl/sr_latch_core.v`):** Synchrones 100-MHz-Strukturmodell ohne kombinatorische LUT-Schleifen (`LUTLP-1`-frei), umschaltbar zwischen **NOR (Active-High)**, **NAND (Active-Low)** und **Gated SR (4-NAND)**.
- **AXI4-Lite-Wrapper (`rtl/axi_sr_latch.v`):** 5-Bit-Adressraum (`0x00..0x18`), `SIM_MODE` für schnelle Simulation, W1P-Steuerbits (`soft_reset`, `clear_cnt`, `sim_release`, `bounce_trig`).
- **Web-Dashboard (`sw/sr_latch_web.py` + `sw/web_ui/`):** Multi-threaded HTTP-Server auf Port `8080` (`192.168.50.2:8080`) mit `/dev/mem` + `mmap`, Live-SVG mit 90°-Pfaden, klickbarer Wahrheitstabelle und `ResizeObserver`-Waveform.

## Register-Map (`0x43C00000`)

| Offset | Name | Zugriff | Beschreibung |
| :--- | :--- | :---: | :--- |
| `0x00` | `REG_CTRL` | R/W | `[1:0]` `mode` (`0=NOR`, `1=NAND`, `2=Gated`), `[3:2]` `race_policy` (`0=Q0`, `1=Q1`, `2=LFSR`), `[4]` `soft_reset` (W1P), `[5]` `clear_cnt` (W1P), `[6]` `sim_release` (W1P), `[7]` `bounce_trig` (W1P) |
| `0x04` | `REG_INPUTS` | R/W | `[0]` `s_in`, `[1]` `r_in`, `[2]` `en_in`, `[3]` `bounce_target` (`0=S`, `1=R`) |
| `0x08` | `REG_STATUS` | R | `[0]` `q`, `[1]` `q_n`, `[2]` `q_prev`, `[3]` `invalid`, `[4]` `race_flag`, `[5]` `changed`, `[8:6]` `last_op`, `[10:9]` `mode_echo`, `[11]` `bounce_active`, `[12]` `s_eff`, `[13]` `r_eff`, `[14]` `en_eff`, `[31:16]` `event_seq` |
| `0x0C` | `REG_CHANGE_CNT` | R | 32-Bit Zähler für `Q`-Zustandswechsel |
| `0x10` | `REG_INVALID_CNT` | R | 32-Bit Zähler für Eintritte in den verbotenen Zustand |
| `0x14` | `REG_RACE_CNT` | R | 32-Bit Zähler für Race-Conditions |
| `0x18` | `REG_VERSION` | R | `0x17010001` |
