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

# Keep all reusable/custom audio logic out of the BD.  Only infrastructure IP
# (DMA and interconnect) is instantiated here; AXI-Stream ports are exported to
# fpga_top.sv.
if {![llength [get_bd_cells -quiet phase2_axi_dma]]} {
  set_property CONFIG.NUM_MI {3} $ctrl_smc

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
  set_property CONFIG.NUM_PORTS {3} $irq_concat

  # Control and DDR paths.
  foreach required_intf [list \
    $ctrl_smc/M02_AXI $dma/S_AXI_LITE \
    $dma/M_AXI_MM2S $mem_smc/S00_AXI \
    $dma/M_AXI_S2MM $mem_smc/S01_AXI \
    $mem_smc/M00_AXI $ps/S_AXI_HP0_FPD] {
    if {![llength [get_bd_intf_pins -quiet $required_intf]]} {
      error "Required Phase-II interface pin is missing: $required_intf"
    }
  }
  connect_bd_intf_net [get_bd_intf_pins $ctrl_smc/M02_AXI] [get_bd_intf_pins $dma/S_AXI_LITE]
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

  # Replace the Phase-I single interrupt with scratch + MM2S + S2MM IRQs.
  set old_irq_net [get_bd_nets -quiet -of_objects [get_bd_pins $ps/pl_ps_irq0]]
  if {[llength $old_irq_net]} { delete_bd_objs $old_irq_net }
  connect_bd_net [get_bd_pins phase1_scratch_gpio/ip2intc_irpt] [get_bd_pins $irq_concat/In0]
  connect_bd_net [get_bd_pins $dma/mm2s_introut] [get_bd_pins $irq_concat/In1]
  connect_bd_net [get_bd_pins $dma/s2mm_introut] [get_bd_pins $irq_concat/In2]
  connect_bd_net [get_bd_pins $irq_concat/dout] [get_bd_pins $ps/pl_ps_irq0]

  assign_bd_address
  set dma_map [get_bd_addr_segs -of_objects [get_bd_addr_spaces $ps/Data] \
    -filter {NAME =~ "*phase2_axi_dma*Reg*"}]
  if {[llength $dma_map] == 1} {
    set_property offset 0xA0020000 $dma_map
    set_property range 64K $dma_map
  }
}

# DMA reset control register. Bit 0 is an active-high, level-sensitive reset
# request. The board button and synchronized reset release are implemented in
# dma_reset_ctrl.sv above the BD. This block only supplies the software bit.
set dma [get_bd_cells phase2_axi_dma]
if {![llength [get_bd_cells -quiet phase2_reset_gpio]]} {
  set_property CONFIG.NUM_MI {4} $ctrl_smc
  set reset_gpio [create_bd_cell -type ip -vlnv xilinx.com:ip:axi_gpio:2.0 phase2_reset_gpio]
  set_property -dict [list \
    CONFIG.C_GPIO_WIDTH {1} \
    CONFIG.C_ALL_OUTPUTS {1} \
    CONFIG.C_DOUT_DEFAULT {0x00000000} \
    CONFIG.C_INTERRUPT_PRESENT {0}] $reset_gpio

  connect_bd_intf_net [get_bd_intf_pins $ctrl_smc/M03_AXI] \
                      [get_bd_intf_pins $reset_gpio/S_AXI]
  connect_bd_net [get_bd_pins $ps/pl_clk0] [get_bd_pins $reset_gpio/s_axi_aclk]
  connect_bd_net [get_bd_pins $rst/peripheral_aresetn] \
                 [get_bd_pins $reset_gpio/s_axi_aresetn]

  make_bd_pins_external [get_bd_pins $reset_gpio/gpio_io_o]
  set_property name dma_sw_reset [get_bd_ports gpio_io_o_0]

  assign_bd_address
  set reset_map [get_bd_addr_segs -of_objects [get_bd_addr_spaces $ps/Data] \
    -filter {NAME =~ "*phase2_reset_gpio*Reg*"}]
  if {[llength $reset_map] == 1} {
    set_property offset 0xA0030000 $reset_map
    set_property range 64K $reset_map
  }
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
set_property CONFIG.ASSOCIATED_BUSIF {M_AXIS_MM2S:S_AXIS_S2MM} [get_bd_ports pl_clk]

regenerate_bd_layout
validate_bd_design
save_bd_design
reset_target all [get_files ${bd_name}.bd]
generate_target all [get_files ${bd_name}.bd]

set wrapper [make_wrapper -files [get_files ${bd_name}.bd] -top -force]
add_files -norecurse $wrapper

set custom_rtl [file join $repo_dir rtl audio_axis_loopback.sv]
set reset_rtl  [file join $repo_dir rtl dma_reset_ctrl.sv]
set fpga_top   [file join $repo_dir rtl fpga_top.sv]
if {![llength [get_files -quiet $custom_rtl]]} { add_files -norecurse $custom_rtl }
if {![llength [get_files -quiet $reset_rtl]]}  { add_files -norecurse $reset_rtl }
if {![llength [get_files -quiet $fpga_top]]}   { add_files -norecurse $fpga_top }
set_property top fpga_top [get_filesets sources_1]
update_compile_order -fileset sources_1

write_hw_platform -fixed -force -file [file join $project_dir audio_dma_phase2.xsa]
puts "PHASE2_STATUS: COMPLETE"
puts "PHASE2_DMA_BASE: 0xA0020000"
puts "PHASE2_STREAM_WIDTH: 64"
close_project
