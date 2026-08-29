# Add the Phase-II DMA data plane to design_1 and connect it to custom RTL
# above the block design.  Run from any directory with:
#   vivado -mode batch -source scripts/build_phase2_dma_loopback.tcl

set script_dir   [file dirname [file normalize [info script]]]
set project_dir  [file normalize [file join $script_dir ..]]
set project_file [file join $project_dir audio_dma.xpr]
set repo_dir     [file normalize [file join $project_dir .. ..]]
set bd_name      design_1

open_project $project_file
set_property target_language Verilog [current_project]
open_bd_design [get_files ${bd_name}.bd]

set ps      [get_bd_cells zynq_ultra_ps_e_0]
set ctrl_smc [get_bd_cells phase1_axi_smc]
set rst     [get_bd_cells phase1_rst]
if {![llength $ps] || ![llength $ctrl_smc] || ![llength $rst]} {
  error "Phase-I PS/PL foundation is required before Phase II"
}

# Remove the legacy AXI GPIO control registers. Their replacement is the
# standalone axi_control_regs.sv block instantiated above this BD.
foreach legacy_cell [list phase1_scratch_gpio phase1_version_gpio \
                          phase1_irq_slice phase1_version_const \
                          phase2_reset_gpio] {
  set cell [get_bd_cells -quiet $legacy_cell]
  if {[llength $cell]} {
    set legacy_maps [get_bd_addr_segs -quiet -of_objects \
      [get_bd_addr_spaces $ps/Data] -filter "NAME =~ *${legacy_cell}*"]
    if {[llength $legacy_maps]} { delete_bd_objs $legacy_maps }
    set intf_nets [get_bd_intf_nets -quiet -of_objects \
      [get_bd_intf_pins -quiet -of_objects $cell]]
    if {[llength $intf_nets]} { delete_bd_objs $intf_nets }
    delete_bd_objs $cell
  }
}
if {[llength [get_bd_ports -quiet dma_sw_reset]]} {
  set sw_reset_net [get_bd_nets -quiet -of_objects [get_bd_ports dma_sw_reset]]
  if {[llength $sw_reset_net]} { delete_bd_objs $sw_reset_net }
  delete_bd_objs [get_bd_ports dma_sw_reset]
}
foreach stale_port [list M02_AXI M03_AXI] {
  set port [get_bd_intf_ports -quiet $stale_port]
  if {[llength $port]} {
    set port_net [get_bd_intf_nets -quiet -of_objects $port]
    if {[llength $port_net]} { delete_bd_objs $port_net }
    delete_bd_objs $port
  }
}
foreach stale_net [list phase1_irq_slice_Dout \
                        phase1_scratch_gpio_gpio_io_o \
                        phase1_version_const_dout] {
  set net [get_bd_nets -quiet $stale_net]
  if {[llength $net]} { delete_bd_objs $net }
}

# Keep all reusable/custom audio logic out of the BD.  Only infrastructure IP
# (DMA and interconnect) is instantiated here; AXI-Stream ports are exported to
# fpga_top.sv.
if {![llength [get_bd_cells -quiet phase2_axi_dma]]} {
  set_property CONFIG.NUM_MI {2} $ctrl_smc

  set dma [create_bd_cell -type ip -vlnv xilinx.com:ip:axi_dma:7.1 phase2_axi_dma]
  set_property -dict [list \
    CONFIG.c_include_sg {0} \
    CONFIG.c_include_mm2s {1} \
    CONFIG.c_include_s2mm {1} \
    CONFIG.c_m_axi_mm2s_data_width {64} \
    CONFIG.c_m_axis_mm2s_tdata_width {64} \
    CONFIG.c_m_axi_s2mm_data_width {64} \
    CONFIG.c_s_axis_s2mm_tdata_width {64} \
    CONFIG.c_mm2s_burst_size {16} \
    CONFIG.c_s2mm_burst_size {16}] $dma

  set mem_smc [create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:1.0 phase2_mem_smc]
  set_property -dict [list CONFIG.NUM_SI {2} CONFIG.NUM_MI {1}] $mem_smc

  set irq_concat [create_bd_cell -type ip -vlnv xilinx.com:ip:xlconcat:2.1 phase2_irq_concat]
  set_property CONFIG.NUM_PORTS {2} $irq_concat

  # Control and DDR paths.
  foreach required_intf [list \
    $ctrl_smc/M01_AXI $dma/S_AXI_LITE \
    $dma/M_AXI_MM2S $mem_smc/S00_AXI \
    $dma/M_AXI_S2MM $mem_smc/S01_AXI \
    $mem_smc/M00_AXI $ps/S_AXI_HP0_FPD] {
    if {![llength [get_bd_intf_pins -quiet $required_intf]]} {
      error "Required Phase-II interface pin is missing: $required_intf"
    }
  }
  connect_bd_intf_net [get_bd_intf_pins $ctrl_smc/M01_AXI] [get_bd_intf_pins $dma/S_AXI_LITE]
  connect_bd_intf_net [get_bd_intf_pins $dma/M_AXI_MM2S] [get_bd_intf_pins $mem_smc/S00_AXI]
  connect_bd_intf_net [get_bd_intf_pins $dma/M_AXI_S2MM] [get_bd_intf_pins $mem_smc/S01_AXI]
  connect_bd_intf_net [get_bd_intf_pins $mem_smc/M00_AXI] [get_bd_intf_pins $ps/S_AXI_HP0_FPD]

  # Export the stream endpoints. Vivado's generated design_1 wrapper remains
  # infrastructure; fpga_top.sv instantiates audio_axis_loopback between them.
  make_bd_intf_pins_external [get_bd_intf_pins $dma/M_AXIS_MM2S]
  set_property name M_AXIS_MM2S [get_bd_intf_ports M_AXIS_MM2S_0]
  make_bd_intf_pins_external [get_bd_intf_pins $dma/S_AXIS_S2MM]
  set_property name S_AXIS_S2MM [get_bd_intf_ports S_AXIS_S2MM_0]

  # One 100 MHz synchronous domain for the Phase-II loopback data plane.
  connect_bd_net [get_bd_pins $ps/pl_clk0] \
    [get_bd_pins $dma/s_axi_lite_aclk] \
    [get_bd_pins $dma/m_axi_mm2s_aclk] \
    [get_bd_pins $dma/m_axi_s2mm_aclk] \
    [get_bd_pins $mem_smc/aclk]
  connect_bd_net [get_bd_pins $rst/interconnect_aresetn] [get_bd_pins $mem_smc/aresetn]
  connect_bd_net [get_bd_pins $rst/peripheral_aresetn] [get_bd_pins $dma/axi_resetn]

  # DMA interrupts only; the external control register bank does not generate
  # an interrupt.
  set old_irq_net [get_bd_nets -quiet -of_objects [get_bd_pins $ps/pl_ps_irq0]]
  if {[llength $old_irq_net]} { delete_bd_objs $old_irq_net }
  connect_bd_net [get_bd_pins $dma/mm2s_introut] [get_bd_pins $irq_concat/In0]
  connect_bd_net [get_bd_pins $dma/s2mm_introut] [get_bd_pins $irq_concat/In1]
  connect_bd_net [get_bd_pins $irq_concat/dout] [get_bd_pins $ps/pl_ps_irq0]

  assign_bd_address
  set dma_map [get_bd_addr_segs -of_objects [get_bd_addr_spaces $ps/Data] \
    -filter {NAME =~ "*phase2_axi_dma*Reg*"}]
  if {[llength $dma_map] == 1} {
    set_property offset 0xA0020000 $dma_map
    set_property range 64K $dma_map
  }
}

set dma [get_bd_cells phase2_axi_dma]

# Rebuild the two-output control SmartConnect after removal of the three AXI
# GPIO slaves: M00 is exported to axi_control_regs.sv; M01 controls AXI DMA.
if {[llength [get_bd_intf_pins -quiet $ctrl_smc/M02_AXI]]} {
  foreach map [get_bd_addr_segs -quiet -of_objects [get_bd_addr_spaces $ps/Data] \
      -filter {NAME =~ "*M_AXI_CTRL*" || NAME =~ "*phase2_axi_dma*"}] {
    delete_bd_objs $map
  }
  foreach intf [list $ps/M_AXI_HPM0_FPD $dma/S_AXI_LITE $ctrl_smc/M00_AXI] {
    set net [get_bd_intf_nets -quiet -of_objects [get_bd_intf_pins -quiet $intf]]
    if {[llength $net]} { delete_bd_objs $net }
  }
  if {[llength [get_bd_intf_ports -quiet M_AXI_CTRL]]} {
    delete_bd_objs [get_bd_intf_ports M_AXI_CTRL]
  }
  delete_bd_objs $ctrl_smc
  set ctrl_smc [create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:1.0 phase1_axi_smc]
  set_property -dict [list CONFIG.NUM_SI {1} CONFIG.NUM_MI {2}] $ctrl_smc
  connect_bd_intf_net [get_bd_intf_pins $ps/M_AXI_HPM0_FPD] \
                      [get_bd_intf_pins $ctrl_smc/S00_AXI]
  connect_bd_net [get_bd_pins $ps/pl_clk0] [get_bd_pins $ctrl_smc/aclk]
  connect_bd_net [get_bd_pins $rst/interconnect_aresetn] \
                 [get_bd_pins $ctrl_smc/aresetn]
}
set dma_ctrl_net [get_bd_intf_nets -quiet -of_objects [get_bd_intf_pins $dma/S_AXI_LITE]]
if {[llength $dma_ctrl_net]} { delete_bd_objs $dma_ctrl_net }
set_property CONFIG.NUM_MI {2} $ctrl_smc
connect_bd_intf_net [get_bd_intf_pins $ctrl_smc/M01_AXI] \
                    [get_bd_intf_pins $dma/S_AXI_LITE]
if {![llength [get_bd_intf_ports -quiet M_AXI_CTRL]]} {
  make_bd_intf_pins_external [get_bd_intf_pins $ctrl_smc/M00_AXI]
  set_property name M_AXI_CTRL [get_bd_intf_ports M00_AXI_0]
}
set_property -dict [list CONFIG.PROTOCOL AXI4LITE CONFIG.DATA_WIDTH 32 \
  CONFIG.ADDR_WIDTH 40] [get_bd_intf_ports M_AXI_CTRL]

# Recreate the IRQ concatenator with just the two DMA interrupts.
set irq_concat [get_bd_cells -quiet phase2_irq_concat]
if {[llength $irq_concat]} {
  set irq_nets [get_bd_nets -quiet -of_objects \
    [get_bd_pins -quiet -of_objects $irq_concat]]
  if {[llength $irq_nets]} { delete_bd_objs $irq_nets }
  delete_bd_objs $irq_concat
}
set irq_concat [create_bd_cell -type ip -vlnv xilinx.com:ip:xlconcat:2.1 phase2_irq_concat]
set_property CONFIG.NUM_PORTS {2} $irq_concat
connect_bd_net [get_bd_pins $dma/mm2s_introut] [get_bd_pins $irq_concat/In0]
connect_bd_net [get_bd_pins $dma/s2mm_introut] [get_bd_pins $irq_concat/In1]
connect_bd_net [get_bd_pins $irq_concat/dout] [get_bd_pins $ps/pl_ps_irq0]

assign_bd_address
set dma_map [get_bd_addr_segs -of_objects [get_bd_addr_spaces $ps/Data] \
  -filter {NAME =~ "*phase2_axi_dma*Reg*"}]
if {[llength $dma_map] == 1} {
  set_property offset 0xA0020000 $dma_map
  set_property range 64K $dma_map
}

# Replace the DMA's direct proc_sys_reset connection with a DMA-only reset
# generated in fpga_top.sv. Also export the original synchronized reset as an
# input to that reset controller.
set dma_reset_net [get_bd_nets -quiet -of_objects [get_bd_pins $dma/axi_resetn]]
if {[llength $dma_reset_net]} {
  disconnect_bd_net $dma_reset_net [get_bd_pins $dma/axi_resetn]
}
if {![llength [get_bd_ports -quiet dma_base_resetn]]} {
  create_bd_port -dir O -type rst dma_base_resetn
  set_property CONFIG.POLARITY ACTIVE_LOW [get_bd_ports dma_base_resetn]
  connect_bd_net [get_bd_pins $rst/peripheral_aresetn] \
                 [get_bd_ports dma_base_resetn]
}
if {![llength [get_bd_ports -quiet dma_resetn]]} {
  create_bd_port -dir I -type rst dma_resetn
  set_property CONFIG.POLARITY ACTIVE_LOW [get_bd_ports dma_resetn]
}
connect_bd_net [get_bd_ports dma_resetn] [get_bd_pins $dma/axi_resetn]

# The exported streams use the same PL clock as the DMA.  Record that
# association explicitly so IP Integrator can validate interface timing.
set_property CONFIG.ASSOCIATED_BUSIF {M_AXIS_MM2S:S_AXIS_S2MM:M_AXI_CTRL} [get_bd_ports pl_clk]

regenerate_bd_layout
validate_bd_design
save_bd_design
reset_target all [get_files ${bd_name}.bd]
generate_target all [get_files ${bd_name}.bd]

set wrapper [make_wrapper -files [get_files ${bd_name}.bd] -top -force]
add_files -norecurse $wrapper

set custom_rtl [file join $repo_dir rtl audio_axis_loopback.sv]
set reset_rtl  [file join $repo_dir rtl dma_reset_ctrl.sv]
set regs_rtl   [file join $repo_dir rtl axi_control_regs.sv]
set fpga_top   [file join $repo_dir rtl fpga_top.sv]
if {![llength [get_files -quiet $custom_rtl]]} { add_files -norecurse $custom_rtl }
if {![llength [get_files -quiet $reset_rtl]]}  { add_files -norecurse $reset_rtl }
if {![llength [get_files -quiet $regs_rtl]]}   { add_files -norecurse $regs_rtl }
if {![llength [get_files -quiet $fpga_top]]}   { add_files -norecurse $fpga_top }
set_property top fpga_top [get_filesets sources_1]
update_compile_order -fileset sources_1

write_hw_platform -fixed -force -file [file join $project_dir audio_dma_phase2.xsa]
puts "PHASE2_STATUS: COMPLETE"
puts "PHASE2_DMA_BASE: 0xA0020000"
puts "PHASE2_CONTROL_BASE: 0xA0000000"
puts "PHASE2_STREAM_WIDTH: 64"
close_project
