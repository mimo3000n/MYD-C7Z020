## J13 (PMOD1) -> DSLogic, Bank 13 = 3,3 V
## J13 Pin 9/10 = GND, Pin 11/12 = VDDIO_13_PL (3,3 V)
set_property -dict {PACKAGE_PIN W10 IOSTANDARD LVCMOS33} [get_ports {la[0]}] ;# J13-1  LP16 async_q
set_property -dict {PACKAGE_PIN W9  IOSTANDARD LVCMOS33} [get_ports {la[1]}] ;# J13-3  LN16 sync_lvl
set_property -dict {PACKAGE_PIN V11 IOSTANDARD LVCMOS33} [get_ports {la[2]}] ;# J13-5  LP21 clk (ODDR)
set_property -dict {PACKAGE_PIN V10 IOSTANDARD LVCMOS33} [get_ports {la[3]}] ;# J13-7  LN21 DUT/1024
set_property -dict {PACKAGE_PIN Y12 IOSTANDARD LVCMOS33} [get_ports {la[4]}] ;# J13-2  LP20 REF/1024
set_property -dict {PACKAGE_PIN Y13 IOSTANDARD LVCMOS33} [get_ports {la[5]}] ;# J13-4  LN20 meas_now
set_property -dict {PACKAGE_PIN T9  IOSTANDARD LVCMOS33} [get_ports {la[6]}] ;# J13-6  LP12 heat_on
set_property -dict {PACKAGE_PIN U10 IOSTANDARD LVCMOS33} [get_ports {la[7]}] ;# J13-8  LN12 win_busy
set_property -dict {SLEW FAST DRIVE 8} [get_ports {la[*]}]
set_false_path -to [get_ports {la[*]}]   ;# reine Beobachtung, kein Timing
