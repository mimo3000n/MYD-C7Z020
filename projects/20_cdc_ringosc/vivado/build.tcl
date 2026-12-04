set proj_name "cdc_ringosc_proj"
set build_dir  [file normalize [pwd]]
set part_name  "xc7z020clg400-1"

create_project $proj_name [file join $build_dir "prj"] -part $part_name -force

set rtl_files [list \
    [file join $build_dir "rtl" "version.vh"] \
    [file join $build_dir "rtl" "cdc_ringosc_core.v"] \
    [file join $build_dir "rtl" "ro_ring.v"] \
    [file join $build_dir "rtl" "heater.v"] \
    [file join $build_dir "rtl" "evt_detect.v"] \
    [file join $build_dir "common_rtl" "evt_log.v"] \
    [file join $build_dir "rtl" "axi_cdc_ringosc.v"] \
]
add_files -norecurse $rtl_files
set_property file_type "Verilog Header" [get_files [file join $build_dir "rtl" "version.vh"]]

set xdc_file [file join $build_dir "vivado" "constraints.xdc"]
if {[file exists $xdc_file]} {
    add_files -fileset constrs_1 -norecurse $xdc_file
}
set xdc_la [file join $build_dir "vivado" "pmod_j13_la.xdc"]
if {[file exists $xdc_la]} {
    add_files -fileset constrs_1 -norecurse $xdc_la
}
set xdc_impl [file join $build_dir "vivado" "constraints_impl.xdc"]
if {![file exists $xdc_impl]} { error "constraints_impl.xdc fehlt: $xdc_impl" }
add_files -fileset constrs_1 -norecurse $xdc_impl
set_property USED_IN_SYNTHESIS false [get_files $xdc_impl]

set_property verilog_define {USE_USR_ACCESSE2=1} [current_fileset]

create_bd_design "design_1"
create_bd_cell -type ip -vlnv xilinx.com:ip:processing_system7:5.5 ps7
# PS7 wie auf dem MYD-C7Z020 (DDR, MIO, Takte): gemeinsames Preset aus common/vivado (gleich wie 15-17)
set ps7_preset [file join $build_dir "common_vivado" "myir_ps7_preset.tcl"]
if {![file exists $ps7_preset]} { error "PS7-Preset fehlt: $ps7_preset" }
source $ps7_preset
apply_bd_automation -rule xilinx.com:bd_rule:processing_system7 -config {make_external "FIXED_IO, DDR" apply_board_preset "0" Master "Disable" Slave "Disable"} [get_bd_cells ps7]

set_property -dict [list \
    CONFIG.PCW_USE_M_AXI_GP0 {1} \
    CONFIG.PCW_FPGA0_CLK_ENABLE {1} \
    CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ {100} \
] [get_bd_cells ps7]

create_bd_cell -type module -reference axi_cdc_ringosc axi_cdc_ringosc_0
create_bd_port -dir O -from 7 -to 0 la
connect_bd_net [get_bd_ports la] [get_bd_pins axi_cdc_ringosc_0/la]

apply_bd_automation -rule xilinx.com:bd_rule:axi4 -config { \
    Clk_master {/ps7/FCLK_CLK0 (100 MHz)} \
    Clk_slave {/ps7/FCLK_CLK0 (100 MHz)} \
    Master {/ps7/M_AXI_GP0} \
    Slave {/axi_cdc_ringosc_0/S_AXI} \
    intc_ip {New AXI Interconnect} \
    master_apm {0} \
} [get_bd_intf_pins /axi_cdc_ringosc_0/S_AXI]

assign_bd_address [get_bd_addr_segs {axi_cdc_ringosc_0/S_AXI/reg0 }]
set_property offset 0x43C00000 [get_bd_addr_segs {ps7/Data/SEG_axi_cdc_ringosc_0_reg0}]
set_property range 64K [get_bd_addr_segs {ps7/Data/SEG_axi_cdc_ringosc_0_reg0}]

validate_bd_design
save_bd_design
make_wrapper -files [get_files [file join $build_dir "prj" "$proj_name.srcs/sources_1/bd/design_1/design_1.bd"]] -top
add_files -norecurse [file join $build_dir "prj" "$proj_name.gen/sources_1/bd/design_1/hdl/design_1_wrapper.v"]
set_property top design_1_wrapper [current_fileset]
update_compile_order -fileset sources_1

launch_runs synth_1 -jobs 4
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] != "100%"} {
    error "Synthesis failed"
}

launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] != "100%"} {
    error "Implementation / bitstream generation failed"
}

open_run impl_1
report_timing_summary -file [file join $build_dir "timing_summary.rpt"]
report_utilization -file [file join $build_dir "utilization.rpt"]

# TIMING-CHECK: kein Bitstream-Export, wenn Setup/Hold verletzt sind oder sich Latches eingeschlichen haben
set wns [get_property SLACK [get_timing_paths -setup -max_paths 1 -nworst 1]]
set whs [get_property SLACK [get_timing_paths -hold  -max_paths 1 -nworst 1]]
set n_latch [llength [get_cells -hier -quiet -filter {PRIMITIVE_TYPE =~ REGISTER.LATCH.*}]]
set n_async [llength [get_cells -hier -quiet -filter {REF_NAME == FDCE || REF_NAME == FDPE}]]
set n_ring  [llength [get_cells -hier -quiet -filter {NAME =~ */u_ring/* && (REF_NAME == LUT1 || REF_NAME == LUT2)}]]
set n_rbufg [llength [get_cells -hier -quiet -filter {NAME =~ */u_ring/u_bufg && REF_NAME == BUFG}]]
set n_ref   [llength [get_cells -hier -quiet -filter {NAME =~ */u_ring_ref/* && (REF_NAME == LUT1 || REF_NAME == LUT2)}]]
set n_fbufg [llength [get_cells -hier -quiet -filter {NAME =~ */u_ring_ref/u_bufg && REF_NAME == BUFG}]]
set n_heat  [llength [get_cells -hier -quiet -filter {NAME =~ */u_heat/*sh_reg* && REF_NAME == FDRE}]]
set n_srl   [llength [get_cells -hier -quiet -filter {NAME =~ */u_heat/* && REF_NAME =~ SRL*}]]
# Heizgruppen einzeln: Anzahl FFs und tatsaechlich belegter Y-Bereich (Soll aus constraints_impl.xdc)
set heat_place ""
set heat_bad ""
foreach g {0 1 2 3} {
    set cs [get_cells -hier -quiet -filter "NAME =~ */u_heat/g_grp?${g}?.sh_reg* && REF_NAME == FDRE"]
    set ys {}
    foreach loc [get_property LOC $cs] { if {[regexp {Y([0-9]+)$} $loc -> y]} { lappend ys $y } }
    set ys [lsort -integer $ys]
    append heat_place " G${g}=[llength $cs]FF@Y[lindex $ys 0]-[lindex $ys end]"
    if {[llength $cs] != 4096} { append heat_bad " G${g}=[llength $cs]" }
}
# Ringplatzierung: Soll aus constraints_impl.xdc, Ist ins Protokoll (DUT und REF muessen gleich aussehen)
set rp [open [file join $build_dir "ring_place.rpt"] w]
set n_loc 0
foreach c [lsort [get_cells -hier -filter {(NAME =~ */u_ring/* || NAME =~ */u_ring_ref/*) && (REF_NAME == LUT1 || REF_NAME == LUT2)}]] {
    if {[get_property IS_LOC_FIXED $c]} { incr n_loc }
    puts $rp "$c LOC=[get_property LOC $c] BEL=[get_property BEL $c] FIXED=[get_property IS_LOC_FIXED $c]"
}
foreach n [get_nets -hier -filter {NAME =~ */u_ring/n* || NAME =~ */u_ring_ref/n*}] {
    puts $rp "$n PIPs=[llength [get_pips -quiet -of_objects $n]]"
}
close $rp
report_power -file [file join $build_dir "power.rpt"]
report_clocks -file [file join $build_dir "clocks.rpt"]
report_cdc -details -file [file join $build_dir "cdc_report.rpt"]
report_drc -file [file join $build_dir "drc.rpt"]
puts "CHECK: WNS=$wns ns WHS=$whs ns Latches=$n_latch FDCE/FDPE=$n_async Ring-LUTs=$n_ring Ring-BUFG=$n_rbufg REF-LUTs=$n_ref REF-BUFG=$n_fbufg LOC=$n_loc Heiz-FF=$n_heat SRL=$n_srl"
if {$wns < 0 || $whs < 0} { error "Timing nicht erfuellt: WNS=$wns WHS=$whs" }
if {$n_latch != 0} { error "Latches im Design: $n_latch" }
if {$n_async != 0} { error "Asynchrone Resets im Design: $n_async" }
if {$n_ring != 15 || $n_rbufg != 1} { error "Ringoszillator unvollstaendig: $n_ring LUTs (soll 15), $n_rbufg BUFG (soll 1)" }
if {$n_ref != 15 || $n_fbufg != 1} { error "REF-Ring unvollstaendig: $n_ref LUTs (soll 15), $n_fbufg BUFG (soll 1)" }
if {$n_loc != 30} { error "Ringplatzierung nicht fixiert: $n_loc von 30 LUTs" }
puts "CHECK-HEAT:$heat_place"
if {$n_heat != 16384 || $n_srl != 0} { error "Heizer: $n_heat FFs (soll 16384), $n_srl SRL (soll 0)" }
if {$heat_bad ne ""} { error "Heizgruppen nicht je 4096 FFs:$heat_bad" }

set bit_src [glob -nocomplain [file join $build_dir "prj" "$proj_name.runs/impl_1/*.bit"]]
if {[llength $bit_src] == 0} {
    error "No bitstream generated"
}
file copy -force [lindex $bit_src 0] [file join $build_dir "cdc_ringosc.bit"]
