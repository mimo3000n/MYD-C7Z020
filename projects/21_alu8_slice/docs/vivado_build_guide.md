# Vivado Build TCL Guide (`build.tcl`) — Bitstream Generation & Automation

This document details the structure, execution flow, and verification checks within `vivado/build.tcl`, which automates the complete Xilinx Vivado design flow from source integration to bitstream generation for the MYD-C7Z020-V2 board.

---

## 1. Overview of the Vivado Project Mode

The script uses **Vivado Project Mode** (`create_project`), which manages source file sets, IP definitions, synthesis runs, and implementation runs within a structured project directory (`prj/`).

---

## 2. Step-by-Step Script Breakdown

### A. Project Initialization
```tcl
set proj_name "alu8_slice_proj"
set build_dir  [file normalize [pwd]]
set part_name  "xc7z020clg400-1"

create_project $proj_name [file join $build_dir "prj"] -part $part_name -force
```
- Sets project parameters for the Xilinx Zynq-7000 SoC (`xc7z020clg400-1` device used on MYD-C7Z020-V2).
- Force-creates the project workspace in `prj/`.

### B. Adding RTL Sources & Constraints
```tcl
set rtl_files [list \
    [file join $build_dir "rtl" "version.vh"] \
    [file join $build_dir "rtl" "alu4_slice.v"] \
    [file join $build_dir "rtl" "alu8_slice_core.v"] \
    [file join $build_dir "rtl" "alu8_ref.v"] \
    [file join $build_dir "rtl" "alu_selftest.v"] \
    [file join $build_dir "rtl" "evt_detect.v"] \
    [file join $build_dir "common_rtl" "evt_log.v"] \
    [file join $build_dir "rtl" "axi_alu8_slice.v"] \
]
add_files -norecurse $rtl_files
set_property file_type "Verilog Header" [get_files [file join $build_dir "rtl" "version.vh"]]

set xdc_file [file join $build_dir "vivado" "constraints.xdc"]
if {[file exists $xdc_file]} {
    add_files -fileset constrs_1 -norecurse $xdc_file
}
```
- Registers all Verilog source files, shared common RTL files, and version headers.
- Adds XDC physical constraints (`constraints.xdc`, e.g., configuring `BITSTREAM.CONFIG.USR_ACCESS TIMESTAMP`).

### C. Block Design (BD) & Zynq PS7 Integration
```tcl
create_bd_design "design_1"
create_bd_cell -type ip -vlnv xilinx.com:ip:processing_system7:5.5 ps7
set ps7_preset [file join $build_dir "common_vivado" "myir_ps7_preset.tcl"]
source $ps7_preset
apply_bd_automation -rule xilinx.com:bd_rule:processing_system7 -config {make_external "FIXED_IO, DDR" apply_board_preset "0" Master "Disable" Slave "Disable"} [get_bd_cells ps7]

set_property -dict [list \
    CONFIG.PCW_USE_M_AXI_GP0 {1} \
    CONFIG.PCW_FPGA0_CLK_ENABLE {1} \
    CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ {100} \
] [get_bd_cells ps7]
```
- Instantiates the Zynq Processing System 7 (`ps7`).
- Loads board-specific presets (`myir_ps7_preset.tcl`) for DDR RAM, MIO pins, and clock frequencies.
- Enables Master AXI GP0 interface and generates a 100 MHz `FCLK_CLK0` clock for the PL (Programmable Logic).

### D. Custom IP Integration & AXI Interconnect
```tcl
create_bd_cell -type module -reference axi_alu8_slice axi_alu8_slice_0

apply_bd_automation -rule xilinx.com:bd_rule:axi4 -config { \
    Clk_master {/ps7/FCLK_CLK0 (100 MHz)} \
    Clk_slave {/ps7/FCLK_CLK0 (100 MHz)} \
    Master {/ps7/M_AXI_GP0} \
    Slave {/axi_alu8_slice_0/S_AXI} \
    intc_ip {New AXI Interconnect} \
    master_apm {0} \
} [get_bd_intf_pins /axi_alu8_slice_0/S_AXI]

assign_bd_address [get_bd_addr_segs {axi_alu8_slice_0/S_AXI/reg0 }]
set_property offset 0x43C00000 [get_bd_addr_segs {ps7/Data/SEG_axi_alu8_slice_0_reg0}]
set_property range 64K [get_bd_addr_segs {ps7/Data/SEG_axi_alu8_slice_0_reg0}]

validate_bd_design
save_bd_design
make_wrapper -files [get_files [file join $build_dir "prj" "$proj_name.srcs/sources_1/bd/design_1/design_1.bd"]] -top
add_files -norecurse [file join $build_dir "prj" "$proj_name.gen/sources_1/bd/design_1/hdl/design_1_wrapper.v"]
set_property top design_1_wrapper [current_fileset]
update_compile_order -fileset sources_1
```
- Instantiates the custom RTL module `axi_alu8_slice` as a Block Design module reference.
- Connects PS7 M_AXI_GP0 to the peripheral via AXI Interconnect using IP automation.
- Maps the memory address space to `0x43C00000` with a 64KB range.
- Generates the top-level HDL wrapper (`design_1_wrapper.v`).

---

## 3. Synthesis, Implementation & Bitstream Generation

```tcl
launch_runs synth_1 -jobs 4
wait_on_run synth_1

launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1
```
- Launches logic synthesis (`synth_1`).
- Proceeds through implementation (place & route) directly to bitstream generation (`write_bitstream`).

---

## 4. Quality & Timing Post-Checks

The script enforces strict design quality gates before exporting the final bitstream:

```tcl
open_run impl_1
report_timing_summary -file [file join $build_dir "timing_summary.rpt"]
report_utilization -file [file join $build_dir "utilization.rpt"]

set wns [get_property SLACK [get_timing_paths -setup -max_paths 1 -nworst 1]]
set whs [get_property SLACK [get_timing_paths -hold  -max_paths 1 -nworst 1]]
set n_latch [llength [get_cells -hier -quiet -filter {PRIMITIVE_TYPE =~ REGISTER.LATCH.*}]]
set n_fdce  [llength [get_cells -hier -quiet -filter {REF_NAME == FDCE}]]

if {$wns < 0 || $whs < 0} { error "Timing nicht erfuellt: WNS=$wns WHS=$whs" }
if {$n_latch != 0} { error "Latches im Design: $n_latch" }
if {$n_fdce != 1} { error "Erwartet genau 1 FDCE (q_fdce), gefunden: $n_fdce" }
```

1. **Timing Compliance**: Fails if Worst Negative Slack (`WNS`) or Worst Hold Slack (`WHS`) is negative.
2. **Latch Check**: Fails if any asynchronous latches (`PRIMITIVE_TYPE =~ REGISTER.LATCH.*`) are inferred.
3. **Flip-Flop Validation**: Verifies expected register count (`FDCE`).
4. **Bitstream Export**: Copies the generated `.bit` file to the workspace root (`alu8_slice.bit`).
