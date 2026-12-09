# build.tcl - Vivado-Batch-Build (Grundbaustein-Vorlage)
# Alle rtl/*.v werden eingebunden; Top im Block Design ist axi_mux, la[7:0] geht auf J13.

# --- Build-Checks: je Projekt hier anpassen ---------------------------------
set EXPECT_FDCE   0      ;# nur synchrone Resets
set EXPECT_LATCH  0
# Zellpruefungen nach der Implementierung: {Instanzmuster REF_NAME Anzahl} ...
# Beispiel: {{*/u_core/u_lut* LUT3 1}}  - Abbruch bei Abweichung
set EXPECT_CELLS  {
    {*/u_core/u_mux2/* LUT3 1}
    {*/u_core/u_tern/* LUT6 1}
    {*/u_core/u_case/* LUT6 1}
    {*/u_core/u_idx/*  LUT6 1}
    {*/u_core/u_gate/* LUT6 1}
    {*/u_core/*        LUT4 1}
}
# Zellzaehlung je Instanz (cells.rpt) fuer alle Zellen unter diesem Muster
set CELL_SCOPE    "*/u_core/*"
# FFs je Register (ffs.rpt) im Geruest einschliesslich Kern
set FF_SCOPE      "*/axi_*_0/inst/*"
# ---------------------------------------------------------------------------

set proj_name "mux_proj"
set build_dir  [file normalize [pwd]]
set part_name  "xc7z020clg400-1"

create_project $proj_name [file join $build_dir "prj"] -part $part_name -force

set rtl_files [concat [glob [file join $build_dir "rtl" "*.v"]] \
                      [list [file join $build_dir "rtl" "version.vh"] \
                            [file join $build_dir "common_rtl" "evt_log.v"]]]
add_files -norecurse $rtl_files
set_property file_type "Verilog Header" [get_files [file join $build_dir "rtl" "version.vh"]]
foreach xdc [glob -nocomplain [file join $build_dir "vivado" "*.xdc"]] {
    add_files -fileset constrs_1 -norecurse $xdc
}
set_property verilog_define {USE_USR_ACCESSE2=1} [current_fileset]

create_bd_design "design_1"
create_bd_cell -type ip -vlnv xilinx.com:ip:processing_system7:5.5 ps7
set ps7_preset [file join $build_dir "common_vivado" "myir_ps7_preset.tcl"]
if {![file exists $ps7_preset]} { error "PS7-Preset fehlt: $ps7_preset" }
source $ps7_preset
apply_bd_automation -rule xilinx.com:bd_rule:processing_system7 -config {make_external "FIXED_IO, DDR" apply_board_preset "0" Master "Disable" Slave "Disable"} [get_bd_cells ps7]
set_property -dict [list CONFIG.PCW_USE_M_AXI_GP0 {1} CONFIG.PCW_FPGA0_CLK_ENABLE {1} \
    CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ {100}] [get_bd_cells ps7]

create_bd_cell -type module -reference axi_mux axi_mux_0
apply_bd_automation -rule xilinx.com:bd_rule:axi4 -config { \
    Clk_master {/ps7/FCLK_CLK0 (100 MHz)} Clk_slave {/ps7/FCLK_CLK0 (100 MHz)} \
    Master {/ps7/M_AXI_GP0} Slave {/axi_mux_0/S_AXI} intc_ip {New AXI Interconnect} master_apm {0} \
} [get_bd_intf_pins /axi_mux_0/S_AXI]
create_bd_port -dir O -from 7 -to 0 la
connect_bd_net [get_bd_ports la] [get_bd_pins axi_mux_0/la]

assign_bd_address [get_bd_addr_segs {axi_mux_0/S_AXI/reg0 }]
set_property offset 0x43C00000 [get_bd_addr_segs {ps7/Data/SEG_axi_mux_0_reg0}]
set_property range 64K [get_bd_addr_segs {ps7/Data/SEG_axi_mux_0_reg0}]

validate_bd_design
save_bd_design
make_wrapper -files [get_files [file join $build_dir "prj" "$proj_name.srcs/sources_1/bd/design_1/design_1.bd"]] -top
add_files -norecurse [file join $build_dir "prj" "$proj_name.gen/sources_1/bd/design_1/hdl/design_1_wrapper.v"]
set_property top design_1_wrapper [current_fileset]
update_compile_order -fileset sources_1

launch_runs synth_1 -jobs 4
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] != "100%"} { error "Synthesis failed" }
launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] != "100%"} { error "Implementation / bitstream generation failed" }

open_run impl_1
report_timing_summary -file [file join $build_dir "timing_summary.rpt"]
report_utilization -file [file join $build_dir "utilization.rpt"]
report_utilization -hierarchical -file [file join $build_dir "utilization_hier.rpt"]
source [file join $build_dir "vivado" "cell_count.tcl"]
cell_count $CELL_SCOPE [file join $build_dir "cells.rpt"]
ff_count $FF_SCOPE [file join $build_dir "ffs.rpt"]

# Harte Checks: kein Bitstream-Export bei Timing-, Latch-, FDCE- oder Zellabweichung
set wns [get_property SLACK [get_timing_paths -setup -max_paths 1 -nworst 1]]
set whs [get_property SLACK [get_timing_paths -hold  -max_paths 1 -nworst 1]]
set n_latch [llength [get_cells -hier -quiet -filter {PRIMITIVE_TYPE =~ REGISTER.LATCH.*}]]
set n_fdce  [llength [get_cells -hier -quiet -filter {REF_NAME == FDCE}]]
puts "CHECK: WNS=$wns ns WHS=$whs ns Latches=$n_latch FDCE=$n_fdce"
if {$wns < 0 || $whs < 0} { error "Timing nicht erfuellt: WNS=$wns WHS=$whs" }
if {$n_latch != $EXPECT_LATCH} { error "Latches im Design: $n_latch (erwartet $EXPECT_LATCH)" }
if {$n_fdce != $EXPECT_FDCE} { error "FDCE: $n_fdce (erwartet $EXPECT_FDCE)" }
foreach e $EXPECT_CELLS { expect_cells {*}$e }

set bit_src [glob -nocomplain [file join $build_dir "prj" "$proj_name.runs/impl_1/*.bit"]]
if {[llength $bit_src] == 0} { error "No bitstream generated" }
file copy -force [lindex $bit_src 0] [file join $build_dir "mux.bit"]
