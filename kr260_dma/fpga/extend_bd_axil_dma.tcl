set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_axil_dma/kr260_axil_dma.xpr
update_ip_catalog -rebuild
open_bd_design [get_files kria_axil_kit.bd]

# The cloned BD references kr260_axil_regs_0 at the catalog version
# current when kr260_axil's own BD was last saved -- package_axil_regs.tcl
# has since repackaged it (widened MODE, new WAV ports), which locks the
# cell until explicitly upgraded. Must happen before any further BD edits
# or validate_bd_design refuses to run at all.
set stale [get_ips -all -filter {IPDEF =~ "user.org:user:kr260_axil_regs:*"}]
if {[llength $stale] != 0} { upgrade_ip $stale }

set ps [get_bd_cells zynq_ultra_ps_e_0]

# Keep the existing AXI-Lite FxLMS register path on HPM0_LPD. Add the
# proven KR260 audio-DMA path on HPM1_FPD/HP0_FPD, matching extend_bd_audio.
set_property -dict [list \
  CONFIG.PSU__USE__S_AXI_GP2 {1} \
  CONFIG.PSU__USE__M_AXI_GP1 {1} \
] $ps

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

# WAV control lives entirely in kr260_axil_regs.sv (widened MODE + new
# CW_WAV_CTRL/SW_AUDIO_STATUS fields, see kr260_axil_regs.sv and
# add_wav_ports_axil_dma.tcl) -- no second axi_gpio IP here, one control
# interface for the whole combined design.

make_bd_intf_pins_external -name M_AXIS_MM2S [get_bd_intf_pins axi_dma_0/M_AXIS_MM2S]
make_bd_intf_pins_external -name S_AXIS_S2MM [get_bd_intf_pins axi_dma_0/S_AXIS_S2MM]
set_property CONFIG.FREQ_HZ 99999001 [get_bd_intf_ports M_AXIS_MM2S]
set_property CONFIG.FREQ_HZ 99999001 [get_bd_intf_ports S_AXIS_S2MM]
set_property CONFIG.ASSOCIATED_BUSIF {M_AXIS_MM2S:S_AXIS_S2MM} [get_bd_ports pl_clk]

validate_bd_design
save_bd_design
close_project
puts "EXTEND_BD_AXIL_DMA_DONE"
