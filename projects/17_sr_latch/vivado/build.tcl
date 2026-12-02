set proj_name "sr_latch"
set part_name "xc7z020clg400-1"
set build_dir "D:/vivado_builds/17_sr_latch"
set out_dir   "${build_dir}/out"

file mkdir $out_dir
create_project -force $proj_name $build_dir -part $part_name

add_files -norecurse [list \
    "${build_dir}/rtl/version.vh" \
    "${build_dir}/rtl/sr_latch_core.v" \
    "${build_dir}/rtl/evt_detect.v" \
    "${build_dir}/rtl/evt_log.v" \
    "${build_dir}/rtl/axi_sr_latch.v" \
]

# USR_ACCESSE2 aktivieren & Bitstream-Timestamp-Constraint laden
set_property verilog_define {USE_USR_ACCESSE2=1} [current_fileset]
add_files -fileset constrs_1 -norecurse "${build_dir}/vivado/constraints.xdc"
update_compile_order -fileset sources_1

create_bd_design "system"

create_bd_cell -type ip -vlnv xilinx.com:ip:processing_system7:5.5 ps7
source "${build_dir}/vivado/myir_ps7_preset.tcl"

set_property -dict [list \
    CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ {100} \
    CONFIG.PCW_USE_M_AXI_GP0 {1} \
    CONFIG.PCW_EN_CLK0_PORT {1} \
    CONFIG.PCW_EN_RST0_PORT {1} \
] [get_bd_cells ps7]

create_bd_cell -type module -reference axi_sr_latch axi_sr_latch_0

create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 rst_ps7_100M
create_bd_cell -type ip -vlnv xilinx.com:ip:axi_interconnect:2.1 ps7_0_axi_periph
set_property -dict [list CONFIG.NUM_MI {1}] [get_bd_cells ps7_0_axi_periph]

apply_bd_automation -rule xilinx.com:bd_rule:processing_system7 \
    -config {make_external "FIXED_IO, DDR" Master "Disable" Slave "Disable"} \
    [get_bd_cells ps7]

connect_bd_net [get_bd_pins ps7/FCLK_CLK0] \
    [get_bd_pins ps7/M_AXI_GP0_ACLK] \
    [get_bd_pins rst_ps7_100M/slowest_sync_clk] \
    [get_bd_pins ps7_0_axi_periph/ACLK] \
    [get_bd_pins ps7_0_axi_periph/S00_ACLK] \
    [get_bd_pins ps7_0_axi_periph/M00_ACLK] \
    [get_bd_pins axi_sr_latch_0/S_AXI_ACLK]

connect_bd_net [get_bd_pins ps7/FCLK_RESET0_N] [get_bd_pins rst_ps7_100M/ext_reset_in]
connect_bd_net [get_bd_pins rst_ps7_100M/interconnect_aresetn] [get_bd_pins ps7_0_axi_periph/ARESETN]
connect_bd_net [get_bd_pins rst_ps7_100M/peripheral_aresetn] \
    [get_bd_pins ps7_0_axi_periph/S00_ARESETN] \
    [get_bd_pins ps7_0_axi_periph/M00_ARESETN] \
    [get_bd_pins axi_sr_latch_0/S_AXI_ARESETN]

connect_bd_intf_net [get_bd_intf_pins ps7/M_AXI_GP0] [get_bd_intf_pins ps7_0_axi_periph/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins ps7_0_axi_periph/M00_AXI] [get_bd_intf_pins axi_sr_latch_0/S_AXI]

assign_bd_address -offset 0x43C00000 -range 0x00010000 \
    -target_address_space [get_bd_addr_spaces ps7/Data] \
    [get_bd_addr_segs axi_sr_latch_0/S_AXI/reg0] -force

validate_bd_design
save_bd_design

make_wrapper -files [get_files "${build_dir}/${proj_name}.srcs/sources_1/bd/system/system.bd"] -top
add_files -norecurse "${build_dir}/${proj_name}.gen/sources_1/bd/system/hdl/system_wrapper.v"
set_property top system_wrapper [current_fileset]
update_compile_order -fileset sources_1

launch_runs synth_1 -jobs 8
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] != "100%"} {
    error "Synthese fehlgeschlagen!"
}

launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] != "100%"} {
    error "Implementation/Bitstream fehlgeschlagen!"
}

open_run impl_1
report_timing_summary -file "${out_dir}/timing_summary.rpt"
report_utilization    -file "${out_dir}/utilization.rpt"

# TIMING-CHECK: Abbruch bei Setup-/Hold-Verletzung oder Latch, bevor ein Bitstream exportiert wird
set wns [get_property SLACK [get_timing_paths -setup -max_paths 1 -nworst 1]]
set whs [get_property SLACK [get_timing_paths -hold  -max_paths 1 -nworst 1]]
set n_latch [llength [get_cells -hier -quiet -filter {PRIMITIVE_TYPE =~ REGISTER.LATCH.*}]]
set n_async [llength [get_cells -hier -quiet -filter {REF_NAME == FDCE || REF_NAME == FDPE}]]
puts "CHECK: WNS=$wns ns WHS=$whs ns Latches=$n_latch FDCE/FDPE=$n_async"
if {$wns < 0 || $whs < 0} { error "Timing nicht erfuellt: WNS=$wns WHS=$whs" }
if {$n_latch != 0} { error "Latches im Design: $n_latch" }

file copy -force "${build_dir}/${proj_name}.runs/impl_1/system_wrapper.bit" "${out_dir}/system_wrapper.bit"
puts "=== VIVADO BUILD OK: ${out_dir}/system_wrapper.bit ==="
