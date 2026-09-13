set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_audio/kr260_audio.xpr
open_bd_design [get_files kria_starter_kit.bd]

set ps [get_bd_cells zynq_ultra_ps_e_0]

# S_AXI_HP0_FPD for the DMA's two memory-mapped masters (M_AXI_MM2S,
# M_AXI_S2MM). M_AXI_HPM1_FPD (fixed low aperture 0xB0000000, not
# 0xA0000000/M_AXI_HPM0_FPD -- learned the hard way in the axi_mcdma design
# that 0xA0000000 collides with a pre-existing "fabric@a0000000"
# generic-uio placeholder already bound on the KR260 target board) for both
# axi_dma_0's own S_AXI_LITE control registers and this design's separate
# custom control-register block.
set_property -dict [list \
  CONFIG.PSU__USE__S_AXI_GP2 {1} \
  CONFIG.PSU__USE__M_AXI_GP1 {1} \
] $ps

# No interrupt wiring: sw/i2s_wav_tool.c's UIO approach polls MM2S_SR/
# S2MM_SR directly rather than waiting on an interrupt, so this design has
# no PL-to-PS interrupt at all -- also sidesteps the SPI89 conflict
# entirely rather than needing another xlconcat bit-shift workaround.
create_bd_cell -type ip -vlnv xilinx.com:ip:axi_dma:7.1 axi_dma_0
set_property -dict [list \
  CONFIG.c_include_sg {0} \
  CONFIG.c_sg_include_stscntrl_strm {0} \
  CONFIG.c_m_axi_mm2s_data_width {64} \
  CONFIG.c_m_axis_mm2s_tdata_width {64} \
  CONFIG.c_mm2s_burst_size {16} \
  CONFIG.c_include_mm2s_dre {0} \
  CONFIG.c_include_s2mm {1} \
  CONFIG.c_m_axi_s2mm_data_width {64} \
  CONFIG.c_s_axis_s2mm_tdata_width {64} \
  CONFIG.c_sg_length_width {26} \
  CONFIG.c_s2mm_burst_size {16} \
  CONFIG.c_include_s2mm_dre {0} \
] [get_bd_cells axi_dma_0]

apply_bd_automation -rule xilinx.com:bd_rule:axi4 -config { Clk_master {Auto} Clk_slave {Auto} Clk_xbar {Auto} Master {/zynq_ultra_ps_e_0/M_AXI_HPM1_FPD} Slave {/axi_dma_0/S_AXI_LITE} ddr_seg {Auto} intc_ip {New AXI Interconnect} master_apm {0}} [get_bd_intf_pins axi_dma_0/S_AXI_LITE]
apply_bd_automation -rule xilinx.com:bd_rule:axi4 -config { Clk_master {Auto} Clk_slave {Auto} Clk_xbar {Auto} Master {/axi_dma_0/M_AXI_MM2S} Slave {/zynq_ultra_ps_e_0/S_AXI_HP0_FPD} ddr_seg {Auto} intc_ip {New AXI SmartConnect} master_apm {0}} [get_bd_intf_pins zynq_ultra_ps_e_0/S_AXI_HP0_FPD]
apply_bd_automation -rule xilinx.com:bd_rule:axi4 -config { Clk_master {Auto} Clk_slave {Auto} Clk_xbar {Auto} Master {/axi_dma_0/M_AXI_S2MM} Slave {/zynq_ultra_ps_e_0/S_AXI_HP0_FPD} ddr_seg {Auto} intc_ip {Auto} master_apm {0}} [get_bd_intf_pins axi_dma_0/M_AXI_S2MM]

# Fix up axi_dma_0's own S_AXI_LITE address: apply_bd_automation defaults to
# 0xA0000000 via M_AXI_HPM1_FPD, which is invalid there (that master's own
# fixed aperture is 0xB0000000).
validate_bd_design -quiet
set old_seg [get_bd_addr_segs -quiet -of_objects [get_bd_intf_pins axi_dma_0/S_AXI_LITE]]
set range [get_property RANGE $old_seg]
set seg_name [get_property NAME $old_seg]
if {$old_seg ne ""} { delete_bd_objs $old_seg }
set space [lindex [get_bd_addr_spaces -of_objects [get_bd_intf_pins zynq_ultra_ps_e_0/M_AXI_HPM1_FPD]] 0]
create_bd_addr_seg -range $range -offset 0xB0000000 \
  $space \
  [get_bd_addr_segs axi_dma_0/S_AXI_LITE/Reg] \
  $seg_name

# Second AXI-Lite master (reusing the same M_AXI_HPM1_FPD interconnect) for
# this design's own kr260_audio_ctrl_regs block, external to the BD, exactly
# like zu15mini's own M_AXI_CTRL in design_1.bd.
create_bd_intf_port -mode Master -vlnv xilinx.com:interface:aximm_rtl:1.0 M_AXI_CTRL
# create_bd_intf_port defaults FREQ_HZ to 100000000, which doesn't match
# this design's actual ~99.999MHz pl_clk (99999001) and fails validation --
# set it to match before automation runs, same class of fix as the
# axi_mcdma design's M_AXIS_MM2S clock-association issue.
set_property CONFIG.FREQ_HZ 99999001 [get_bd_intf_ports M_AXI_CTRL]
apply_bd_automation -rule xilinx.com:bd_rule:axi4 -config { Clk_master {Auto} Clk_slave {Auto} Clk_xbar {Auto} Master {/zynq_ultra_ps_e_0/M_AXI_HPM1_FPD} Slave {/M_AXI_CTRL} ddr_seg {Auto} intc_ip {Auto} master_apm {0}} [get_bd_intf_ports M_AXI_CTRL]
# apply_bd_automation already assigned this to 0xB0010000 (right after
# axi_dma_0's own 64KB-aligned S_AXI_LITE window at 0xB0000000) -- no manual
# address fix needed here, unlike axi_dma_0's own S_AXI_LITE above.

# DMA stream ports, external to the BD (fed to/from kr260_top.sv's RTL).
make_bd_intf_pins_external -name M_AXIS_MM2S [get_bd_intf_pins axi_dma_0/M_AXIS_MM2S]
make_bd_intf_pins_external -name S_AXIS_S2MM [get_bd_intf_pins axi_dma_0/S_AXIS_S2MM]

validate_bd_design
save_bd_design
close_project
puts "EXTEND_BD_AUDIO_DONE"
