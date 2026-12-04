set_property BITSTREAM.CONFIG.USR_ACCESS TIMESTAMP [current_design]

# --- Ringoszillator (rtl/ro_ring.v) ---------------------------------------
# Gewollte kombinatorische Schleife: Vivado soll sie weder wegoptimieren noch
# die Implementierung mit DRC LUTLP-1 abbrechen.
set_property ALLOW_COMBINATORIAL_LOOPS TRUE [get_nets -hierarchical -filter {NAME =~ */u_ring/n* || NAME =~ */u_ring_ref/n*}]
set_property SEVERITY {Warning} [get_drc_checks LUTLP-1]
# Nennperiode nur fuer die Timing-Pruefung des Teilers ro_div (die echte Frequenz
# misst RO_FREQ). 5 ns = 200 MHz ist bewusst pessimistisch.
create_clock -name ro_clk -period 5.000 [get_pins -hierarchical -filter {NAME =~ */u_ring/u_bufg/O}]
# REF-Ring (BTI-Test ab 0x2003): gleiche Nennperiode, taktet nur den 4-Bit-Teiler ref_div
create_clock -name ro_ref_clk -period 5.000 [get_pins -hierarchical -filter {NAME =~ */u_ring_ref/u_bufg/O}]
# Taktgruppen und CDC-Waiver: vivado/constraints_impl.xdc (nur Implementierung,
# clk_fpga_0 kommt aus der PS7-IP und existiert in der Top-Synthese noch nicht)
