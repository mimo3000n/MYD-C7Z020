# 18_d_flipflop — Allgemeine Beschreibung

Aufbau auf Basis des `17-sr-latch`-Workflows und der gemeinsamen `common/`-Bausteine für das MYIR MYD-C7Z020-V2 (`xc7z020clg400-1`, AXI4-Lite an `0x43C00000`, `192.168.50.2:8080`).

## Betriebsmodi (`0..3`)
- **Modus 0 (`D-Latch`):** Transparent bei aktivem Enable mit optionalem Prell-Burst.
- **Modus 1 (`Master-Slave`):** Zwei gekoppelte D-Latches mit sichtbarem `master_q` und `slave_q`; `Q` wechselt nur an der steigenden Taktflanke.
- **Modus 2 (`Natives FDRE`):** Synchrone Übernahme an `posedge clk` mit Clock-Enable und synchronem Reset.
- **Modus 3 (`FDRE vs. FDCE`):** Umschaltbare Reset-Semantik zwischen synchronem und asynchronem Reset.

## Setup/Hold & 2-stufiger CDC-Synchronisierer
- Konfigurierbares Setup/Hold-Fenster (`0..15`) mit Verletzungszähler (`viol_cnt`) und Auflösung (`0=Undef/0`, `1=0`, `2=1`, `3=16-bit LFSR`).
- Zweistufiger Flipflop-Synchronisierer (`ASYNC_REG`) mit Ereigniszähler (`cdc_cnt`) sowie Anbindung an `evt_detect.v` und `../common/rtl/evt_log.v`.
