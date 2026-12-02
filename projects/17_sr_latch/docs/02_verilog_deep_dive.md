# 17_sr_latch — Deep-Dive der Verilog-Module

## Entwurfsprinzip: Synchrones 100-MHz-Strukturmodell statt LUT-Schleife

Auf einem FPGA führt eine direkte kombinatorische Rückkopplung zwischen zwei LUTs zu asynchronen Schleifen (`LUTLP-1`-DRC in Vivado) und nicht-deterministischem Schwingverhalten. Deshalb modelliert `17_sr_latch` das SR-Latch **synchron auf `posedge clk` (100 MHz)** mit klar getrennten Steuer-, Zustands-, Zähler- und Ereignissequenz-Registern.

## Modul 1: `rtl/sr_latch_core.v`

### Parameter und Schnittstellen

- `parameter integer SIM_MODE = 0`: Schaltet den Prellteiler `BOUNCE_DIV` von `24'd12_499_999` (125 ms/Schritt = 1,0 s Gesamtdauer bei 100 MHz) auf `24'd3` (4 Takte/Schritt) für schnelle Simulationen.
- **Takte & Resets:** `clk` (100 MHz), aktiv-low `rst_n`, synchrones `soft_reset` (setzt Zustand auf `Q=0, /Q=1`, `last_op = OP_INIT`, bricht aktives Prellen ab) sowie `clear_cnt` (setzt `change_cnt`, `invalid_cnt` und `race_cnt` auf `0`).
- **Betriebseingänge:** `mode[1:0]` (`0=NOR`, `1=NAND`, `2=Gated`), `race_policy[1:0]` (`0=Q0`, `1=Q1`, `2=LFSR`), `s_in`, `r_in`, `en_in`.
- **Prellsteuerung:** `bounce_trig` startet den 8-Schritt-Burst (`BOUNCE_PATTERN = 8'b0111_0101`, bitweise ab `b_idx=0` ausgelesen), `bounce_target` wählt `0=S` oder `1=R`.
- **Zustands- & Diagnoseausgänge:** `q`, `q_n`, `q_prev`, `invalid`, `race_flag`, `changed`, `last_op[2:0]`, `bounce_active`, `s_eff`, `r_eff`, `en_eff`, `event_seq[15:0]` sowie die 32-Bit-Zähler `change_cnt`, `invalid_cnt`, `race_cnt`.

### Normierung der Eingangssignale

Unabhängig vom gewählten Modus leitet `sr_latch_core` zunächst die effektiven Eingänge (`s_eff`, `r_eff`, `en_eff`) ab – bei aktivem Prellburst überschreibt das Bit `BOUNCE_PATTERN[b_idx]` den gewählten Kanal (`0=S`, `1=R`) und legt den Gegenkanal auf den Ruhepegel des Modus (`1` bei NAND, `0` bei NOR/Gated):

~~~verilog
wire gate_en = is_gated ? en_in : 1'b1;
wire set_req = is_nand  ? ~s_eff : (gate_en & s_eff);
wire rst_req = is_nand  ? ~r_eff : (gate_en & r_eff);
wire inv_out_level = (is_nand || is_gated) ? 1'b1 : 1'b0;
~~~

### Operationscodes (`last_op`)

| Code | Konstante | Bedeutung |
| :--- | :--- | :--- |
| `3'd0` | `OP_INIT` | Ausgangszustand nach Reset / `soft_reset` (`Q=0, /Q=1`) |
| `3'd1` | `OP_HOLD` | Halten des komplementären Zustands ohne neuen Wechsel |
| `3'd2` | `OP_SET` | Setzen (`Q=1, /Q=0`), inkrementiert `change_cnt` bei Zustandsänderung |
| `3'd3` | `OP_RESET` | Rücksetzen (`Q=0, /Q=1`), inkrementiert `change_cnt` bei Zustandsänderung |
| `3'd4` | `OP_INVALID` | Verbotener Zustand (`Q=0,/Q=0` bei NOR; `Q=1,/Q=1` bei NAND/Gated), `invalid=1` |
| `3'd5` | `OP_RACE` | Übergang aus `invalid` in Halte-/Sperrzustand (`race_flag=1`, `race_cnt++`) |
| `3'd6` | `OP_LOCKED` | Gated-Modus mit `EN=0` und gültigem Zustand (`en_eff=0`) |

### LFSR und Race-Auflösung

- Ein 16-Bit-Maximal-LFSR (Initialwert `16'hACE1`, Polynom-Taps `lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]`) läuft kontinuierlich mit 100 MHz.
- Beim direkten Übergang aus `invalid == 1` in den Halte- oder Sperrzustand (`!gate_en` oder `!set_req && !rst_req`) wählt `race_q_next` den neuen Zustand: `2'd0` → `0`, `2'd1` → `1`, `2'd2` → `lfsr[0]`. Gleichzeitig werden `q <= race_q_next`, `q_n <= ~race_q_next`, `race_flag <= 1'b1` und `last_op <= OP_RACE` gesetzt.

## Modul 2: `rtl/axi_sr_latch.v`

### AXI4-Lite-Protokoll und Adressdekodierung

- Implementiert einen 32-Bit-AXI4-Lite-Slave mit 5-Bit-Adressbus (`C_S_AXI_ADDR_WIDTH = 5`, Wortdekodierung über `axi_awaddr[4:2]` und `axi_araddr[4:2]`).
- Nutzt `aw_en` zur sauberen Synchronisierung von Write-Address- und Write-Data-Handshake (`slv_reg_wren = axi_wready && S_AXI_WVALID && axi_awready && S_AXI_AWVALID`).
- Unterstützt byte-selektives Schreiben über `S_AXI_WSTRB[0]` und antwortet mit `BRESP = 2'b00` (`OKAY`) sowie `RRESP = 2'b00`.

### Register-Map (`0x43C00000`, erweitert auf `0x00`–`0x30` ab `0x17020000`, aktuell `0x17020001`)

- `0x20` `EVT_STATUS`: `[6:0]` FIFO-Füllstand, `[15]` `OVERFLOW`, `[31:16]` `DROPPED`. Kommt direkt aus dem Ausgang `status_word` von `common/rtl/evt_log.v`; Projekt 18 nutzt ab `0x18040000` dasselbe Layout, die Software dekodiert mit `decode_evt_status()` aus `common/py/fpga_common.py`.
- `0x24` `EVT_TS`: 32-Bit-Zeitstempel des Kopf-Eintrags (nicht-destruktiv).
- `0x28` `EVT_DATA`: Gepackte Ereignisdaten (`op`, `mode`, `s/d`, `r`, `en`, `q`, `q_n`, `invalid`, `race_flag`).
- `0x2C` `EVT_CTRL`: Bit 0 = `POP` (Kopf-Eintrag entnehmen), Bit 1 = `CLR_LOG`.
- `0x30` `TIME_NOW`: Aktueller 32-Bit-100-MHz-Freilaufzähler.

### Register-Map (`0x43C00000`)

| Offset | Wortindex | Register | Zugriff | Belegung |
| :--- | :---: | :--- | :---: | :--- |
| `0x00` | `3'd0` | `REG_CTRL` | R/W | `[1:0]` `mode`, `[3:2]` `race_policy`; W1P: `[4]` `soft_reset`, `[5]` `clear_cnt`, `[6]` `sim_release`, `[7]` `bounce_trig` |
| `0x04` | `3'd1` | `REG_INPUTS` | R/W | `[0]` `s_in`, `[1]` `r_in`, `[2]` `en_in`, `[3]` `bounce_target` |
| `0x08` | `3'd2` | `REG_STATUS` | R | `[0]` `q`, `[1]` `q_n`, `[2]` `q_prev`, `[3]` `invalid`, `[4]` `race_flag`, `[5]` `changed`, `[8:6]` `last_op`, `[10:9]` `mode_reg`, `[11]` `bounce_active`, `[12]` `s_eff`, `[13]` `r_eff`, `[14]` `en_eff`, `[31:16]` `event_seq` |
| `0x0C` | `3'd3` | `REG_CHANGE_CNT` | R | 32-Bit Zähler `change_cnt` |
| `0x10` | `3'd4` | `REG_INVALID_CNT` | R | 32-Bit Zähler `invalid_cnt` |
| `0x14` | `3'd5` | `REG_RACE_CNT` | R | 32-Bit Zähler `race_cnt` |
| `0x18` | `3'd6` | `REG_VERSION` | R | `` `SR_LATCH_HW_VERSION `` aus `rtl/version.vh` (aktuell `32'h1701_0003`) |
| `0x1C` | `3'd7` | `REG_BUILD_TS` | R | Xilinx `USR_ACCESSE2.DATA` (32-Bit Bitstream-Zeitstempel via `` `ifdef USE_USR_ACCESSE2 ``; Sim-Fallback `2026-11-30 12:34:56`) |

### Besonderheit `soft_reset` und `sim_release`

- W1P-Impulse (`soft_reset_pulse`, `clear_cnt_pulse`, `bounce_trig_pulse`) werden am Anfang jedes Taktzyklus auf `0` zurückgesetzt und nur bei passendem Schreibzugriff für genau einen 10-ns-Takt auf `1` gesetzt.
- Beim Schreiben von Bit `4` (`soft_reset`) oder bei geändertem `mode` (`S_AXI_WDATA[1:0] != mode_reg`) löst `axi_sr_latch.v` atomar `soft_reset_pulse` aus und setzt `s_reg`/`r_reg` auf den Haltepegel (`2'b11` bei NAND, sonst `2'b00`) sowie `en_reg <= 1'b1`; bei Bit `6` (`sim_release`) werden nur `s_reg`/`r_reg` ohne Reset umgeschaltet. Frühere Versionen in `REG_CTRL` setzt `axi_sr_latch.v` `s_reg` und `r_reg` im selben Takt auf den neutralen Haltepegel des aktiven Modus (`2'b11` bei `mode == 2'd1` [NAND], sonst `2'b00`; bei `soft_reset` zusätzlich `en_reg <= 1'b1`), sodass der Übergang aus dem verbotenen Zustand (`11 -> 00` bzw. `00 -> 11`) reproduzierbar in einem Takt erfolgt.

## Testbench: `tb/tb_sr_latch.v`

- Instanziiert `axi_sr_latch` mit `SIM_MODE = 1` und 100-MHz-Takt (`always #5 aclk = ~aclk`) und schreibt eine VCD-Datei nach `build/tb_sr_latch.vcd`.
- Kommuniziert ausschließlich über die Tasks `axi_write` und `axi_read` wie das echte PS7-Interface.
- Deckt Versions- und Timestamp-Prüfung (`` `SR_LATCH_HW_VERSION `` + `0x1C`), Reset, NOR (`SET`/`HOLD`/`RESET`/`INVALID`), alle drei Race-Policies (`Q0`, `Q1`, `LFSR`), NAND (`Active-Low` + `00 -> 11` Race), Gated-SR (`EN=0` Sperre + `EN 1 -> 0` Race aus `INVALID`), Prell-Demo auf `S` und `R` (inkl. Prüfung, dass `s_eff` prellt während `Q` exakt einmal kippt) sowie `clear_cnt` mit **33 automatisierten Checks** ab.

## Modul 3: `rtl/evt_detect.v` + `../common/rtl/evt_log.v`

Ab `HW 17.2.1` (`0x17020001`) ist das Ereignis-Log in zwei klar getrennte Module aufgeteilt:

- **`rtl/evt_detect.v` (`u_evt_detect`):** Projektspezifische Änderungserkennung. Verzögert `status_15[14:9]` um einen Takt (`in_d`), bildet `aligned_15 = {in_d, status_15[8:0]}` und vergleicht die überwachten Bits `mon_curr` gegen `mon_prev`. Sobald `armed` gesetzt ist, erzeugt jede Änderung einen 1-Takt-Schreibimpuls `wr_en` mit dem 32-Bit-Nutzdatenwort `wr_data = {event_seq, 1'b0, aligned_15}`.
- **`../common/rtl/evt_log.v` (`u_evt_log`):** Projektübergreifendes Ringpuffer-FIFO mit Parametern `.TS_W(32)`, `.DATA_W(32)`, `.DEPTH(64)`, `.DROP_W(16)` und `.ASYNC_RST(0)`. Ein separater, resetfreier `always @(posedge clk)`-Schreibblock sorgt für verteilten LUT-Speicher (`148` LUTRAM, `0` BRAM) ohne Flipflop-Explosion; Zeiger umbrechen allgemein bei `DEPTH - 1`, und `dropped_cnt` sättigt bei `DROP_MAX`.
- **Äquivalenznachweis:** Verhalten auf vier Ebenen abgesichert — (1) `tb_sr_latch.v` (`49/49`), (2) separater 1:1-Vergleich alt gegen neu über `400.000` Takte mit Überlauf, Sättigung und Reset im Betrieb (0 Abweichungen, nicht im Repo), (3) `common/tb/tb_evt_log.v` (damals `83.141/83.141`, seit der Vereinheitlichung von `EVT_STATUS` `345.553/345.553` inkl. `status_word` und 16-Bit-Sättigung, gegen Referenzmodell über `u_ref`, `u_small`, `u_odd`, `u_async`) sowie (4) Live-Board-Abnahme (`0x17020001`, 5/5 Live-Screenshots).
