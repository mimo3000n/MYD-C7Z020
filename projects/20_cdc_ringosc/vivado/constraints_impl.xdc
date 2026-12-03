# constraints_impl.xdc - nur Implementierung (USED_IN_SYNTHESIS false, siehe build.tcl)
# Ring und clk_fpga_0 sind unabhaengig: Uebergaenge laufen ueber 2-FF-Synchronisierer
# (ASYNC_REG) oder sind quasi-statisch (div_k, ro_en).
set_clock_groups -asynchronous -group [get_clocks clk_fpga_0] -group [get_clocks ro_clk]

# Gewollte CDC-Abweichungen (report_cdc zeigt sie als "Waived"):
# 1) async_q wird von zwei parallelen ersten Stufen A/B abgetastet (Messung des Abtastfensters),
#    und sa1 speist im 1-FF-Modus direkt den Zaehlpfad -> fuer Vivado "unknown CDC circuitry".
create_waiver -type CDC -id {CDC-1} -user mimo3000n \
  -from [get_pins -hierarchical -filter {NAME =~ */u_core/async_q_reg/C}] \
  -to [get_pins -hierarchical -filter {NAME =~ */u_core/sa1_reg/D || NAME =~ */u_core/sb1_reg/D}] \
  -description {Absicht: A/B-Abtastung und 1-FF-Modus fuer die Metastabilitaetsmessung}
# 2) div_k waehlt das Teilerbit im Ring-Takt; nach dem Umschalten ist async_q einige Ringtakte
#    unbestimmt, danach stabil (quasi-statische Konfiguration).
create_waiver -type CDC -id {CDC-1} -user mimo3000n \
  -from [get_pins -hierarchical -filter {NAME =~ */div_k_r_reg*/C}] \
  -to [get_pins -hierarchical -filter {NAME =~ */u_core/async_q_reg/D}] \
  -description {div_k quasi-statisch, Umschalten nur bei Bedienung}
