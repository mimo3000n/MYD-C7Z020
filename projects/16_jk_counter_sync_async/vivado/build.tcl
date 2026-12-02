set proj_name "jk_counter_proj"
set part_name "xc7z020clg400-1"
set build_dir [pwd]
set out_dir "${build_dir}/out"
file mkdir $out_dir

create_project $proj_name "${build_dir}/${proj_name}" -part $part_name -force

add_files -norecurse [list \
    "${build_dir}/rtl/jk_flipflop_core.v" \
    "${build_dir}/rtl/jk_counter_sync.v" \
    "${build_dir}/rtl/jk_counter_async.v" \
    "${build_dir}/rtl/axi_jk_counter.v" \
]
update_compile_order -fileset sources_1

create_bd_design "system"
set ps7 [create_bd_cell -type ip -vlnv xilinx.com:ip:processing_system7:5.5 ps7]

set preset_file "${build_dir}/vivado/myir_ps7_preset.tcl"
if {[file exists $preset_file]} {
    set fp [open $preset_file r]
    set preset_txt [read $fp]
    close $fp
    if {[string match "*proc getPresetInfo*" $preset_txt]} {
        set_property -dict [list CONFIG.PCW_IMPORT_BOARD_PRESET $preset_file] $ps7
    } else {
        source $preset_file
    }
}

set_property -dict [list \
    CONFIG.PCW_USE_M_AXI_GP0 {1} \
    CONFIG.PCW_EN_CLK0_PORT {1} \
    CONFIG.PCW_EN_RST0_PORT {1} \
    CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ {100} \
] $ps7

apply_bd_automation -rule xilinx.com:bd_rule:processing_system7 \
    -config {make_external "FIXED_IO, DDR" apply_board_preset "0" Master "Disable" Slave "Disable"} $ps7

set cnt_ip [create_bd_cell -type module -reference axi_jk_counter axi_jk_counter_0]

apply_bd_automation -rule xilinx.com:bd_rule:axi4 -config { \
    Clk_master {Auto} \
    Clk_slave  {Auto} \
    Clk_xbar   {Auto} \
    Master     {/ps7/M_AXI_GP0} \
    Slave      {/axi_jk_counter_0/S_AXI} \
    ddr_seg    {Auto} \
    intc_ip    {New AXI Interconnect} \
    master_apm {0} \
} [get_bd_intf_pins axi_jk_counter_0/S_AXI]

assign_bd_address
set segs [get_bd_addr_segs -of_objects [get_bd_addr_spaces ps7/Data] -filter {NAME =~ "*axi_jk_counter*"}]
foreach seg $segs {
    set_property offset 0x43C00000 $seg
    set_property range  4K         $seg
}

validate_bd_design
save_bd_design

set bd_file [get_files system.bd]
generate_target all $bd_file
set wrapper_path [make_wrapper -files $bd_file -top]
add_files -norecurse $wrapper_path
set_property top system_wrapper [current_fileset]
update_compile_order -fileset sources_1

launch_runs synth_1 -jobs 8
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] != "100%"} {
    error "Synthesis failed!"
}

launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] != "100%"} {
    error "Implementation / write_bitstream failed!"
}

open_run impl_1
report_timing_summary -delay_type min_max -report_unconstrained -max_paths 5 -file "${out_dir}/timing_summary.rpt"
report_utilization -file "${out_dir}/utilization.rpt"

# TIMING-CHECK: Abbruch bei Setup-/Hold-Verletzung oder Latch, bevor ein Bitstream exportiert wird
set wns [get_property SLACK [get_timing_paths -setup -max_paths 1 -nworst 1]]
set whs [get_property SLACK [get_timing_paths -hold  -max_paths 1 -nworst 1]]
set n_latch [llength [get_cells -hier -quiet -filter {PRIMITIVE_TYPE =~ REGISTER.LATCH.*}]]
set n_async [llength [get_cells -hier -quiet -filter {REF_NAME == FDCE || REF_NAME == FDPE}]]
puts "CHECK: WNS=$wns ns WHS=$whs ns Latches=$n_latch FDCE/FDPE=$n_async"
if {$wns < 0 || $whs < 0} { error "Timing nicht erfuellt: WNS=$wns WHS=$whs" }
if {$n_latch != 0} { error "Latches im Design: $n_latch" }

set bit_src "${build_dir}/${proj_name}/${proj_name}.runs/impl_1/system_wrapper.bit"
file copy -force $bit_src "${out_dir}/system_wrapper.bit"

puts "=== VIVADO BUILD COMPLETE: ${out_dir}/system_wrapper.bit ==="
exit
