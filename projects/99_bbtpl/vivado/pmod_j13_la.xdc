## J13 (PMOD1) -> DSLogic, Bank 13 = 3,3 V (Pins wie 20_cdc_ringosc)
## J13 Pin 9/10 = GND, Pin 11/12 = VDDIO_13_PL (3,3 V), Pin 1 am Dreieck
## Belegung je Projekt: Kommentar hier und Kern-Ausgang la[6:0]; la[7] = Trigger
set_property -dict {PACKAGE_PIN W10 IOSTANDARD LVCMOS33} [get_ports {la[0]}] ;# J13-1  LP16
set_property -dict {PACKAGE_PIN W9  IOSTANDARD LVCMOS33} [get_ports {la[1]}] ;# J13-3  LN16
set_property -dict {PACKAGE_PIN V11 IOSTANDARD LVCMOS33} [get_ports {la[2]}] ;# J13-5  LP21
set_property -dict {PACKAGE_PIN V10 IOSTANDARD LVCMOS33} [get_ports {la[3]}] ;# J13-7  LN21
set_property -dict {PACKAGE_PIN Y12 IOSTANDARD LVCMOS33} [get_ports {la[4]}] ;# J13-2  LP20
set_property -dict {PACKAGE_PIN Y13 IOSTANDARD LVCMOS33} [get_ports {la[5]}] ;# J13-4  LN20
set_property -dict {PACKAGE_PIN T9  IOSTANDARD LVCMOS33} [get_ports {la[6]}] ;# J13-6  LP12
set_property -dict {PACKAGE_PIN U10 IOSTANDARD LVCMOS33} [get_ports {la[7]}] ;# J13-8  LN12 Trigger
set_property -dict {SLEW FAST DRIVE 8} [get_ports {la[*]}]
set_false_path -to [get_ports {la[*]}]   ;# reine Beobachtung, kein Timing
