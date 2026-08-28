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

# Remove only Phase-I cells when rerunning this script. The PS configuration
# and any unrelated project sources are preserved.
set phase1_cells [list \
  phase1_axi_smc \
  phase1_rst \
  phase1_scratch_gpio \
  phase1_version_gpio \
  phase1_irq_slice \
  phase1_version_const]
set phase1_existing true
foreach cell_name $phase1_cells {
  if {![llength [get_bd_cells -quiet $cell_name]]} {
    set phase1_existing false
  }
}

# Preserve existing Phase-I IP instances on normal reruns. Recreating an IP
# with the same BD cell name causes Vivado to allocate a new generated XCI
# suffix, needlessly changing the source BD and accumulating output products.
if {!$phase1_existing} {
foreach cell_name $phase1_cells {
  set cell [get_bd_cells -quiet $cell_name]
  if {[llength $cell]} {
    # Vivado can retain dangling named nets when a connected cell is deleted.
    # Remove both scalar and interface nets first so reruns are deterministic.
    set intf_pins [get_bd_intf_pins -quiet -of_objects $cell]
    if {[llength $intf_pins]} {
      set intf_nets [get_bd_intf_nets -quiet -of_objects $intf_pins]
      if {[llength $intf_nets]} {
        delete_bd_objs $intf_nets
      }
    }
    set pins [get_bd_pins -quiet -of_objects $cell]
    if {[llength $pins]} {
      set nets [get_bd_nets -quiet -of_objects $pins]
      if {[llength $nets]} {
        delete_bd_objs $nets
      }
    }
    delete_bd_objs $cell
  }
}

set axi_smc [create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:1.0 phase1_axi_smc]
set_property -dict [list CONFIG.NUM_SI {1} CONFIG.NUM_MI {2}] $axi_smc

set rst [create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 phase1_rst]

# Channel 1 is a 32-bit software scratch register. Channel 2 is a one-bit
# input driven by scratch bit 0. Changing bit 0 can therefore exercise the
# AXI GPIO interrupt path from userspace.
set scratch [create_bd_cell -type ip -vlnv xilinx.com:ip:axi_gpio:2.0 phase1_scratch_gpio]
set_property -dict [list \
  CONFIG.C_GPIO_WIDTH {32} \
  CONFIG.C_ALL_OUTPUTS {1} \
  CONFIG.C_IS_DUAL {1} \
  CONFIG.C_GPIO2_WIDTH {1} \
  CONFIG.C_ALL_INPUTS_2 {1} \
  CONFIG.C_INTERRUPT_PRESENT {1}] $scratch

# A read-only AXI GPIO exposes a fixed hardware build signature: "FXL1".
set version [create_bd_cell -type ip -vlnv xilinx.com:ip:axi_gpio:2.0 phase1_version_gpio]
set_property -dict [list \
  CONFIG.C_GPIO_WIDTH {32} \
  CONFIG.C_ALL_INPUTS {1} \
  CONFIG.C_INTERRUPT_PRESENT {0}] $version

set irq_slice [create_bd_cell -type ip -vlnv xilinx.com:ip:xlslice:1.0 phase1_irq_slice]
set_property -dict [list \
  CONFIG.DIN_WIDTH {32} \
  CONFIG.DIN_FROM {0} \
  CONFIG.DIN_TO {0} \
  CONFIG.DOUT_WIDTH {1}] $irq_slice

set version_const [create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 phase1_version_const]
set_property -dict [list \
  CONFIG.CONST_WIDTH {32} \
  CONFIG.CONST_VAL {0x46584C31}] $version_const

# Clock and reset distribution.
connect_bd_net [get_bd_pins $ps/pl_clk0] \
  [get_bd_pins $axi_smc/aclk] \
  [get_bd_pins $rst/slowest_sync_clk] \
  [get_bd_pins $scratch/s_axi_aclk] \
  [get_bd_pins $version/s_axi_aclk] \
  [get_bd_pins $ps/maxihpm0_fpd_aclk] \
  [get_bd_pins $ps/saxihp0_fpd_aclk]

connect_bd_net [get_bd_pins $ps/pl_resetn0] [get_bd_pins $rst/ext_reset_in]
connect_bd_net [get_bd_pins $rst/interconnect_aresetn] [get_bd_pins $axi_smc/aresetn]
connect_bd_net [get_bd_pins $rst/peripheral_aresetn] \
  [get_bd_pins $scratch/s_axi_aresetn] \
  [get_bd_pins $version/s_axi_aresetn]

# AXI-Lite control path.
connect_bd_intf_net [get_bd_intf_pins $ps/M_AXI_HPM0_FPD] [get_bd_intf_pins $axi_smc/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins $axi_smc/M00_AXI] [get_bd_intf_pins $scratch/S_AXI]
connect_bd_intf_net [get_bd_intf_pins $axi_smc/M01_AXI] [get_bd_intf_pins $version/S_AXI]

# Fixed version value and software-generated interrupt test loop.
connect_bd_net [get_bd_pins $version_const/dout] [get_bd_pins $version/gpio_io_i]
connect_bd_net [get_bd_pins $scratch/gpio_io_o] [get_bd_pins $irq_slice/Din]
connect_bd_net [get_bd_pins $irq_slice/Dout] [get_bd_pins $scratch/gpio2_io_i]
connect_bd_net [get_bd_pins $scratch/ip2intc_irpt] [get_bd_pins $ps/pl_ps_irq0]

# Stable Phase-I address map.
assign_bd_address
set scratch_seg [get_bd_addr_segs $scratch/S_AXI/Reg]
set version_seg [get_bd_addr_segs $version/S_AXI/Reg]
set scratch_map [get_bd_addr_segs -of_objects [get_bd_addr_spaces $ps/Data] -filter {NAME =~ "*phase1_scratch_gpio*"}]
set version_map [get_bd_addr_segs -of_objects [get_bd_addr_spaces $ps/Data] -filter {NAME =~ "*phase1_version_gpio*"}]
if {[llength $scratch_map] == 1} {
  set_property offset 0xA0000000 $scratch_map
  set_property range 64K $scratch_map
}
if {[llength $version_map] == 1} {
  set_property offset 0xA0010000 $version_map
  set_property range 64K $version_map
}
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
puts "PHASE1_SCRATCH_BASE: 0xA0000000"
puts "PHASE1_VERSION_BASE: 0xA0010000"
puts "PHASE1_VERSION_VALUE: 0x46584C31"

close_project
