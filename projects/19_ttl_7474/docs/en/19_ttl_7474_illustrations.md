<!-- source: ../19_ttl_7474_doku.md sha256:013be181e48d4f4f -->
# Project 19_ttl_7474 – Illustration plates (MYD-C7Z020-V2 / Zynq-7020)

*Deutsche Fassung: [../19_ttl_7474_doku.md](../19_ttl_7474_doku.md)*

Illustrations, imported with `scripts/import_images.sh`. The actual documentation is in `01`–`04`. The plates themselves are labeled in German.

## 1. Overview (74xx74, 100 MHz core, t_pd & AXI4-Lite)
![74xx74 overview](../images/01_7474_uebersicht.jpg)

## 2. 74x74 pinout & dual flip-flop structure
![74x74 pinout](../images/02_74x74_pinout.png)

## 3. CDC timing & 2-stage synchronizer
![CDC timing](../images/03_cdc_timing.png)

## 4. CDC failure modes & FPGA placement with ASYNC_REG
![CDC failure modes and ASYNC_REG](../images/04_cdc_fehler_async_reg.jpg)

## 5. Structure of cdc_sync_2ff & instantiation
![cdc_sync_2ff anatomy](../images/05_cdc_sync_2ff_anatomie.jpg)
