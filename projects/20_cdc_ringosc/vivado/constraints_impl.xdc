# constraints_impl.xdc - nur Implementierung (USED_IN_SYNTHESIS false, siehe build.tcl)
# Ring und clk_fpga_0 sind unabhaengig: Uebergaenge laufen ueber 2-FF-Synchronisierer
# (ASYNC_REG) oder sind quasi-statisch (div_k, ro_en).
set_clock_groups -asynchronous -group [get_clocks clk_fpga_0] -group [get_clocks ro_clk] -group [get_clocks ro_ref_clk]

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

# --- BTI-Test (HW 0x2003): handplatzierte Ringe in Taktregion X1Y2 ----------------------
# Build 0x20020001 belegte nur X0Y1/X0Y2 (alter Ring X32..X48, Y50..Y71); X1Y2 war frei.
# DUT und REF bekommen dieselbe relative Platzierung (Stufe j -> Slice Y0+j/4, LUT A..D),
# 6 Zeilen Abstand, beide oberhalb der HCLK-Zeile (Y125): gleiche Leitungen, gleiche Temperatur.
# Pblocks: keine Fremdlogik (EXCLUDE_PLACEMENT). Kein CONTAIN_ROUTING: ein 1-CLB-Block hat zu
# wenig Leitungen (Route 35-8, 28 Pins offen). Die Leitungen vergleicht ring_place.rpt (PIPs).

# DUT: SLICE_X80Y130..SLICE_X80Y133
set_property LOC SLICE_X80Y130 [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring/u_nand}]
set_property BEL A6LUT [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring/u_nand}]
set_property LOC SLICE_X80Y130 [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring/g_inv[1].u_inv}]
set_property BEL B6LUT [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring/g_inv[1].u_inv}]
set_property LOC SLICE_X80Y130 [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring/g_inv[2].u_inv}]
set_property BEL C6LUT [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring/g_inv[2].u_inv}]
set_property LOC SLICE_X80Y130 [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring/g_inv[3].u_inv}]
set_property BEL D6LUT [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring/g_inv[3].u_inv}]
set_property LOC SLICE_X80Y131 [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring/g_inv[4].u_inv}]
set_property BEL A6LUT [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring/g_inv[4].u_inv}]
set_property LOC SLICE_X80Y131 [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring/g_inv[5].u_inv}]
set_property BEL B6LUT [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring/g_inv[5].u_inv}]
set_property LOC SLICE_X80Y131 [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring/g_inv[6].u_inv}]
set_property BEL C6LUT [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring/g_inv[6].u_inv}]
set_property LOC SLICE_X80Y131 [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring/g_inv[7].u_inv}]
set_property BEL D6LUT [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring/g_inv[7].u_inv}]
set_property LOC SLICE_X80Y132 [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring/g_inv[8].u_inv}]
set_property BEL A6LUT [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring/g_inv[8].u_inv}]
set_property LOC SLICE_X80Y132 [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring/g_inv[9].u_inv}]
set_property BEL B6LUT [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring/g_inv[9].u_inv}]
set_property LOC SLICE_X80Y132 [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring/g_inv[10].u_inv}]
set_property BEL C6LUT [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring/g_inv[10].u_inv}]
set_property LOC SLICE_X80Y132 [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring/g_inv[11].u_inv}]
set_property BEL D6LUT [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring/g_inv[11].u_inv}]
set_property LOC SLICE_X80Y133 [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring/g_inv[12].u_inv}]
set_property BEL A6LUT [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring/g_inv[12].u_inv}]
set_property LOC SLICE_X80Y133 [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring/g_inv[13].u_inv}]
set_property BEL B6LUT [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring/g_inv[13].u_inv}]
set_property LOC SLICE_X80Y133 [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring/g_inv[14].u_inv}]
set_property BEL C6LUT [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring/g_inv[14].u_inv}]
create_pblock pb_ring_dut
resize_pblock pb_ring_dut -add {SLICE_X80Y130:SLICE_X81Y133}
add_cells_to_pblock pb_ring_dut [get_cells -hierarchical -filter {NAME =~ */u_core/u_ring/* && (REF_NAME == LUT1 || REF_NAME == LUT2)}]
set_property EXCLUDE_PLACEMENT true [get_pblocks pb_ring_dut]

# REF: SLICE_X80Y136..SLICE_X80Y139
set_property LOC SLICE_X80Y136 [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring_ref/u_nand}]
set_property BEL A6LUT [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring_ref/u_nand}]
set_property LOC SLICE_X80Y136 [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring_ref/g_inv[1].u_inv}]
set_property BEL B6LUT [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring_ref/g_inv[1].u_inv}]
set_property LOC SLICE_X80Y136 [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring_ref/g_inv[2].u_inv}]
set_property BEL C6LUT [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring_ref/g_inv[2].u_inv}]
set_property LOC SLICE_X80Y136 [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring_ref/g_inv[3].u_inv}]
set_property BEL D6LUT [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring_ref/g_inv[3].u_inv}]
set_property LOC SLICE_X80Y137 [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring_ref/g_inv[4].u_inv}]
set_property BEL A6LUT [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring_ref/g_inv[4].u_inv}]
set_property LOC SLICE_X80Y137 [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring_ref/g_inv[5].u_inv}]
set_property BEL B6LUT [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring_ref/g_inv[5].u_inv}]
set_property LOC SLICE_X80Y137 [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring_ref/g_inv[6].u_inv}]
set_property BEL C6LUT [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring_ref/g_inv[6].u_inv}]
set_property LOC SLICE_X80Y137 [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring_ref/g_inv[7].u_inv}]
set_property BEL D6LUT [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring_ref/g_inv[7].u_inv}]
set_property LOC SLICE_X80Y138 [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring_ref/g_inv[8].u_inv}]
set_property BEL A6LUT [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring_ref/g_inv[8].u_inv}]
set_property LOC SLICE_X80Y138 [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring_ref/g_inv[9].u_inv}]
set_property BEL B6LUT [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring_ref/g_inv[9].u_inv}]
set_property LOC SLICE_X80Y138 [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring_ref/g_inv[10].u_inv}]
set_property BEL C6LUT [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring_ref/g_inv[10].u_inv}]
set_property LOC SLICE_X80Y138 [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring_ref/g_inv[11].u_inv}]
set_property BEL D6LUT [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring_ref/g_inv[11].u_inv}]
set_property LOC SLICE_X80Y139 [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring_ref/g_inv[12].u_inv}]
set_property BEL A6LUT [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring_ref/g_inv[12].u_inv}]
set_property LOC SLICE_X80Y139 [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring_ref/g_inv[13].u_inv}]
set_property BEL B6LUT [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring_ref/g_inv[13].u_inv}]
set_property LOC SLICE_X80Y139 [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring_ref/g_inv[14].u_inv}]
set_property BEL C6LUT [get_cells {design_1_i/axi_cdc_ringosc_0/inst/u_core/u_ring_ref/g_inv[14].u_inv}]
create_pblock pb_ring_ref
resize_pblock pb_ring_ref -add {SLICE_X80Y136:SLICE_X81Y139}
add_cells_to_pblock pb_ring_ref [get_cells -hierarchical -filter {NAME =~ */u_core/u_ring_ref/* && (REF_NAME == LUT1 || REF_NAME == LUT2)}]
set_property EXCLUDE_PLACEMENT true [get_pblocks pb_ring_ref]

# Heizer: 4 x 4096 FFs in Taktregion X1Y0, weit weg von den Ringen und der uebrigen Logik
create_pblock pb_heat
resize_pblock pb_heat -add {SLICE_X50Y0:SLICE_X113Y49}
add_cells_to_pblock pb_heat [get_cells -hierarchical -filter {NAME =~ */u_heat/* && PRIMITIVE_GROUP == FLOP_LATCH}]
