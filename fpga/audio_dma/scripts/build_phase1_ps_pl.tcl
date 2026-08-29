# Build the Phase-I ZU15EG PS/PL foundation in the existing audio_dma project.
# Run with:
#   vivado -mode batch -source scripts/build_phase1_ps_pl.tcl

set script_dir [file dirname [file normalize [info script]]]
set project_dir [file normalize [file join $script_dir ..]]
set project_file [file join $project_dir audio_dma.xpr]
set bd_name design_1

if {![file exists $project_file]} {
  error "Vivado project not found: $project_file"
}

open_project $project_file
set_property target_language Verilog [current_project]

# The legacy XDC constrains PL ports that are not present in the Phase-I
# wrapper. Preserve it for the board-I/O phase, but do not apply stale
# get_ports constraints to this PS/PL foundation.
set legacy_xdc [get_files -quiet zu15eg_pin.xdc]
if {[llength $legacy_xdc]} {
  set_property IS_ENABLED false $legacy_xdc
}

open_bd_design [get_files ${bd_name}.bd]

set ps [get_bd_cells zynq_ultra_ps_e_0]
if {[llength $ps] != 1} {
  error "Expected one zynq_ultra_ps_e_0 instance"
}

# Enable the PS/PL interfaces required by the control plane and future DMA.
# M_AXI_HPM0_FPD: PS software -> PL AXI-Lite registers.
# S_AXI_HP0_FPD:  PL DMA -> PS DDR (connected in Phase II).
set_property -dict [list \
  CONFIG.PSU__FPGA_PL0_ENABLE {1} \
  CONFIG.PSU__CRL_APB__PL0_REF_CTRL__FREQMHZ {100} \
  CONFIG.PSU__USE__M_AXI_GP0 {1} \
  CONFIG.PSU__MAXIGP0__DATA_WIDTH {32} \
  CONFIG.PSU__USE__S_AXI_GP2 {1} \
  CONFIG.PSU__SAXIGP2__DATA_WIDTH {128} \
  CONFIG.PSU__USE__IRQ0 {1}] $ps
# The reset-count parameter is disabled until fabric reset is enabled, so
# these settings intentionally use two ordered set_property calls.
set_property CONFIG.PSU__USE__FABRIC__RST {1} $ps
set_property CONFIG.PSU__NUM_FABRIC_RESETS {1} $ps

# Phase I exports one AXI4-Lite master to the standalone register bank. No AXI
# GPIO is instantiated, so Linux does not create an AXI-GPIO platform device.
if {![llength [get_bd_cells -quiet phase1_axi_smc]]} {
  set axi_smc [create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:1.0 phase1_axi_smc]
  set_property -dict [list CONFIG.NUM_SI {1} CONFIG.NUM_MI {1}] $axi_smc
} else {
  set axi_smc [get_bd_cells phase1_axi_smc]
}
if {![llength [get_bd_cells -quiet phase1_rst]]} {
  set rst [create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 phase1_rst]
} else {
  set rst [get_bd_cells phase1_rst]
}

if {![llength [get_bd_intf_nets -quiet -of_objects [get_bd_intf_pins $ps/M_AXI_HPM0_FPD]]]} {
  connect_bd_intf_net [get_bd_intf_pins $ps/M_AXI_HPM0_FPD] [get_bd_intf_pins $axi_smc/S00_AXI]
}
if {![llength [get_bd_intf_ports -quiet M_AXI_CTRL]]} {
  make_bd_intf_pins_external [get_bd_intf_pins $axi_smc/M00_AXI]
  set_property name M_AXI_CTRL [get_bd_intf_ports M00_AXI_0]
}
set_property -dict [list CONFIG.PROTOCOL AXI4LITE CONFIG.DATA_WIDTH 32 \
  CONFIG.ADDR_WIDTH 40] [get_bd_intf_ports M_AXI_CTRL]

connect_bd_net [get_bd_pins $ps/pl_clk0] [get_bd_pins $axi_smc/aclk] \
  [get_bd_pins $rst/slowest_sync_clk] [get_bd_pins $ps/maxihpm0_fpd_aclk] \
  [get_bd_pins $ps/saxihp0_fpd_aclk]
connect_bd_net [get_bd_pins $ps/pl_resetn0] [get_bd_pins $rst/ext_reset_in]
connect_bd_net [get_bd_pins $rst/interconnect_aresetn] [get_bd_pins $axi_smc/aresetn]

assign_bd_address
set ctrl_map [get_bd_addr_segs -of_objects [get_bd_addr_spaces $ps/Data] \
  -filter {NAME =~ "*M_AXI_CTRL*"}]
if {[llength $ctrl_map] == 1} {
  set_property offset 0xA0000000 $ctrl_map
  set_property range 64K $ctrl_map
}

regenerate_bd_layout
validate_bd_design
save_bd_design

generate_target all [get_files ${bd_name}.bd]

# Recreate the HDL wrapper so it follows the updated block design.
set wrapper [make_wrapper -files [get_files ${bd_name}.bd] -top -force]
add_files -norecurse $wrapper
set_property top ${bd_name}_wrapper [get_filesets sources_1]
update_compile_order -fileset sources_1

# Export a hardware handoff without a bitstream. PetaLinux can consume this
# XSA while implementation and board-specific PL I/O are added separately.
write_hw_platform -fixed -force -file [file join $project_dir audio_dma_phase1.xsa]

puts "PHASE1_STATUS: COMPLETE"
puts "PHASE1_CONTROL_BASE: 0xA0000000"

close_project
