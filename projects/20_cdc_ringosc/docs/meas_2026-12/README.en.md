<!-- source: README.md sha256:9875c282441e4c24 -->
# Measurement data project 20, December 2026

*Deutsche Fassung: [README.md](README.md)*

DSLogic U3Pro16 on J13: CH0 = J13-7 DUT/1024, CH1 = J13-2 REF/1024, CH2 = J13-6 heater phase
(CDC measurement: CH0 = J13-1 async_q, CH1 = J13-3 sync_lvl, CH2 = J13-5 clk).
The raw data (DSView CSV, compressed) are not in the repo but in the archive
D:\fpga_meas\20_cdc_ringosc\ (gzip).

| File | Content | HW |
| --- | --- | --- |
| heat_161031_10ms.tsv / _1ms.tsv / .png | single switch-off step, all groups, old placement | 0x20030000 |
| heatseq_10ms.tsv | group sequence 5 s, old placement | 0x20030000 |
| heatseq15_alt_*.tsv | group sequence 15 s, old placement | 0x20030000 |
| heatseq15_neu_10ms.tsv / .png | group sequence 15 s, distance series | 0x20030001 |
| lockin_g{0,1,2,3}_n8_fold.tsv | lock-in per group, period 2.68 s | 0x20040000 |
| lockin_g0_n6_fold.tsv / _n10_fold.tsv | lock-in G0, period 0.67 s / 10.7 s | 0x20040000 |

Evaluation: scripts/la_heatstep.py, la_heatgroups.py, la_lockin.py, la_fold2tau.py.
Results and interpretation: [docs/en/01, sections 5 and 6](../en/01_general_description.md).
