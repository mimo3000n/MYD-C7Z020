# 17_sr_latch — Deep-Dive der Verilog-Module

## Synchrones 100-MHz-Modell
Statt einer kombinatorischen LUT-Rückkopplungsschleife (`LUTLP-1`) läuft der Kern synchron auf `posedge clk` (100 MHz), damit Zustände, Zähler und Ereignisse reproduzierbar und timing-sauber bleiben.

## `rtl/sr_latch_core.v`
- **Parameter:** `SIM_MODE` (`0` = 125 ms/Schritt, `1` = 4 Takte/Schritt).
- **Steuerung:** `rst_n`, `soft_reset` (`Q=0, /Q=1`, `OP_INIT`), `clear_cnt`, `mode[1:0]`, `race_policy[1:0]`, `s_in`, `r_in`, `en_in`, `bounce_trig`, `bounce_target`.
- **Zustände (`last_op`):** `0=INIT`, `1=HOLD`, `2=SET`, `3=RESET`, `4=INVALID`, `5=RACE`, `6=LOCKED`.
- **LFSR:** 16-Bit-LFSR (`16'hACE1`, Taps `15, 13, 12, 10`) liefert bei `race_policy == 2` das Bit `lfsr[0]`.

## `rtl/axi_sr_latch.v`
- 32-Bit-AXI4-Lite-Slave (`0x00..0x18`, `REG_VERSION = 0x17010001`), W1P-Impulse (`soft_reset`, `clear_cnt`, `bounce_trig`) sowie `sim_release` zum 1-Takt-Loslassen auf den Haltepegel (`2'b11` bei NAND, sonst `2'b00`).

## `tb/tb_sr_latch.v`
- Testbench mit `SIM_MODE=1` und 100-MHz-Takt; prüft alle Modi, Race-Policies, `INVALID`, Prell-Demo auf `S` und `R` sowie Zähler-Reset (`28/28` Pass).
