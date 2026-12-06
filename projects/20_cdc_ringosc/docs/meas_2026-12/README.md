# Messdaten Projekt 20, Dezember 2026

*English version: [README.en.md](README.en.md)*

DSLogic U3Pro16 an J13: CH0 = J13-7 DUT/1024, CH1 = J13-2 REF/1024, CH2 = J13-6 Heizphase
(CDC-Messung: CH0 = J13-1 async_q, CH1 = J13-3 sync_lvl, CH2 = J13-5 clk).
Rohdaten (DSView-CSV, compressed) liegen nicht im Repo, sondern im Archiv
D:\fpga_meas\20_cdc_ringosc\ (gzip).

| Datei | Inhalt | HW |
| --- | --- | --- |
| heat_161031_10ms.tsv / _1ms.tsv / .png | einzelner Ausschaltsprung, alle Gruppen, alte Platzierung | 0x20030000 |
| heatseq_10ms.tsv | Gruppen-Sequenz 5 s, alte Platzierung | 0x20030000 |
| heatseq15_alt_*.tsv | Gruppen-Sequenz 15 s, alte Platzierung | 0x20030000 |
| heatseq15_neu_10ms.tsv / .png | Gruppen-Sequenz 15 s, Abstandsreihe | 0x20030001 |
| lockin_g{0,1,2,3}_n8_fold.tsv | Lock-in je Gruppe, Periode 2,68 s | 0x20040000 |
| lockin_g0_n6_fold.tsv / _n10_fold.tsv | Lock-in G0, Periode 0,67 s / 10,7 s | 0x20040000 |

Auswertung: scripts/la_heatstep.py, la_heatgroups.py, la_lockin.py, la_fold2tau.py.
Ergebnisse und Deutung: [docs/01, Abschnitte 5 und 6](../01_allgemeine_beschreibung.md).
