# 18_d_flipflop — Verilog Deep Dive & AXI4-Lite Register-Map

## Modul-Hierarchie

- `rtl/d_flipflop_core.v`: Synchroner 100-MHz-Kern (`LUTLP-1`-frei), 4 Modi (`0=D-Latch`, `1=Master-Slave`, `2=FDRE`, `3=FDRE/FDCE`), Prell-Burst, Setup-/Hold-Fenster (`0..15`), `viol_policy` und 2-stufiger CDC-Synchronisierer.
- `rtl/evt_detect.v`: Zustandswechsel-Detektor für den Event-Log.
- `../common/rtl/evt_log.v`: 64-Einträge-LUTRAM-FIFO (`20x RAM64M`) mit 32-Bit-Zeitstempel, Overflow-Flag und sättigendem Drop-Zähler.
- `rtl/axi_d_flipflop.v`: AXI4-Lite-Slave an `0x43C00000` mit `rtl/version.vh` (`0x18000001`) und `USR_ACCESSE2` (`USE_USR_ACCESSE2=1`).

## AXI4-Lite Register-Map (`0x43C00000`)

| Offset | Index | Register | Zugriff | Beschreibung |
| :--- | :---: | :--- | :---: | :--- |
| `0x00` | `0x0` | `REG_CTRL` | R/W | `[1:0]` mode, `[3:2]` viol_policy, `[4]` async_rst_sel, `[5]` ce_en; W1P: `[6]` soft_reset, `[7]` clear_cnt, `[8]` step_clk, `[9]` bounce_trig |
| `0x04` | `0x1` | `REG_INPUTS` | R/W | `[0]` d_in, `[1]` en_in, `[2]` rst_in, `[3]` bounce_target, `[7:4]` setup_win, `[11:8]` hold_win |
| `0x08` | `0x2` | `REG_STATUS` | R | `[15:0]` Status (`q`, `q_n`, `master_q`, `slave_q`, `changed`, `viol_flag`, `cdc_flag`, Echo), `[31:16]` `event_seq` |
| `0x0C` | `0x3` | `REG_VIOL_CNT` | R | 32-Bit Setup-/Hold-Verletzungszähler |
| `0x10` | `0x4` | `REG_CDC_CNT` | R | 32-Bit CDC-Synchronisierer-Zähler |
| `0x14` | `0x5` | `REG_CHANGE_CNT` | R | 32-Bit `Q`-Wechselzähler |
| `0x18` | `0x6` | `REG_VERSION` | R | Hardware-Version (`0x18000001`) |
| `0x1C` | `0x7` | `REG_BUILD_TS` | R | Xilinx `USR_ACCESSE2` Bitstream-Timestamp |
| `0x20` | `0x8` | `EVT_STATUS` | R | `[6:0]` FIFO-Füllstand, `[8]` overflow, `[31:16]` dropped |
| `0x24` | `0x9` | `EVT_TS` | R | 32-Bit Zeitstempel des FIFO-Head-Eintrags |
| `0x28` | `0xA` | `EVT_DATA` | R | 32-Bit Payload des FIFO-Head-Eintrags |
| `0x2C` | `0xB` | `EVT_CTRL` | W1P | `[0]` `evt_pop`, `[1]` `evt_clr_log` |
| `0x30` | `0xC` | `TIME_NOW` | R | 32-Bit 100-MHz-Freilaufzähler (`ticks_now`) |
