set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_dma/kr260_dma.xpr
open_bd_design [get_files kria_starter_kit.bd]

set ps [get_bd_cells zynq_ultra_ps_e_0]

# --- PS: enable the AXI master (control) and AXI slave (DDR access) ports,
# and set PL1 to the I2S MCLK rate (12.288MHz = 256 * 48kHz). Mirrors the
# fxlms audio_dma project's own PS config (M_AXI_GP0->M_AXI_HPM0_FPD,
# S_AXI_GP2->S_AXI_HP0_FPD), a proven-working pattern in this Vivado 2024.2
# environment, rather than the tutorial's LPD-master variant.
set_property -dict [list \
  CONFIG.PSU__USE__M_AXI_GP0 {1} \
  CONFIG.PSU__USE__S_AXI_GP2 {1} \
  CONFIG.PSU__CRL_APB__PL1_REF_CTRL__FREQMHZ {12.288} \
] $ps

# --- Reset generators for the two clock domains (100MHz control/DMA, and
# 12.288MHz I2S MCLK), mirroring the reference design's two independent
# proc_sys_reset blocks.
create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 proc_sys_reset_100
connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_clk0] [get_bd_pins proc_sys_reset_100/slowest_sync_clk]
connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_resetn0] [get_bd_pins proc_sys_reset_100/ext_reset_in]

create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 proc_sys_reset_mclk
connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_clk1] [get_bd_pins proc_sys_reset_mclk/slowest_sync_clk]
connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_resetn0] [get_bd_pins proc_sys_reset_mclk/ext_reset_in]

# --- AXI Multichannel DMA: 2 MM2S (PS->PL) channels. MCDMA requires at
# least 1 S2MM channel even though this design is playback-only (matching
# audioplayer_c.c's RX_CHANNEL_COUNT=0) -- that channel is simply left
# unconnected.
create_bd_cell -type ip -vlnv xilinx.com:ip:axi_mcdma:1.2 axi_mcdma_0
set_property -dict [list \
  CONFIG.c_num_mm2s_channels {2} \
  CONFIG.c_num_s2mm_channels {1} \
  CONFIG.c_m_axi_mm2s_data_width {32} \
  CONFIG.c_m_axis_mm2s_tdata_width {32} \
] [get_bd_cells axi_mcdma_0]

# PS control master -> MCDMA S_AXI_LITE (creates/extends an AXI Interconnect).
apply_bd_automation -rule xilinx.com:bd_rule:axi4 -config { Clk_master {Auto} Clk_slave {Auto} Clk_xbar {Auto} Master {/zynq_ultra_ps_e_0/M_AXI_HPM0_FPD} Slave {/axi_mcdma_0/S_AXI_LITE} ddr_seg {Auto} intc_ip {New AXI Interconnect} master_apm {0}} [get_bd_intf_pins axi_mcdma_0/S_AXI_LITE]

# MCDMA's two memory-mapped masters (data fetch + scatter-gather descriptor
# fetch) both need DDR access -> PS DDR slave (creates, then extends, one
# SmartConnect).
apply_bd_automation -rule xilinx.com:bd_rule:axi4 -config { Clk_master {Auto} Clk_slave {Auto} Clk_xbar {Auto} Master {/axi_mcdma_0/M_AXI_MM2S} Slave {/zynq_ultra_ps_e_0/S_AXI_HP0_FPD} ddr_seg {Auto} intc_ip {New AXI SmartConnect} master_apm {0}} [get_bd_intf_pins zynq_ultra_ps_e_0/S_AXI_HP0_FPD]
apply_bd_automation -rule xilinx.com:bd_rule:axi4 -config { Clk_master {Auto} Clk_slave {Auto} Clk_xbar {Auto} Master {/axi_mcdma_0/M_AXI_SG} Slave {/zynq_ultra_ps_e_0/S_AXI_HP0_FPD} ddr_seg {Auto} intc_ip {Auto} master_apm {0}} [get_bd_intf_pins axi_mcdma_0/M_AXI_SG]

# --- Interrupts: concat the 2 MM2S + 1 (unused) S2MM channel interrupts
# into PS IRQ0.
create_bd_cell -type ip -vlnv xilinx.com:ip:xlconcat:2.1 xlconcat_irq
set_property CONFIG.NUM_PORTS {3} [get_bd_cells xlconcat_irq]
connect_bd_net [get_bd_pins axi_mcdma_0/mm2s_ch1_introut] [get_bd_pins xlconcat_irq/In0]
connect_bd_net [get_bd_pins axi_mcdma_0/mm2s_ch2_introut] [get_bd_pins xlconcat_irq/In1]
connect_bd_net [get_bd_pins axi_mcdma_0/s2mm_ch1_introut] [get_bd_pins xlconcat_irq/In2]
connect_bd_net [get_bd_pins xlconcat_irq/dout] [get_bd_pins zynq_ultra_ps_e_0/pl_ps_irq0]
set_property -dict [list CONFIG.PSU__USE__IRQ0 {1}] $ps

# --- TDEST-based demux of MCDMA's single combined MM2S stream into 2
# per-channel streams: xilinx.com:ip:axis_interconnect is flagged
# "unsupported" for block-design insertion on this part/Vivado version
# (create_bd_cell hard-errors on it, even though create_ip alone accepts
# it standalone) -- and the tutorial itself reports axis_switch's TDEST
# handling didn't work for its use case either. Rather than fight IP
# catalog issues, MCDMA's M_AXIS_MM2S is exposed at the block design
# boundary and demuxed by a small hand-written RTL module
# (axis_tdest_demux.sv) outside the BD, in the top-level wrapper --
# consistent with how this project already keeps custom/audio-path RTL
# outside the BD rather than packaging it as IP.
make_bd_intf_pins_external -name M_AXIS_MM2S [get_bd_intf_pins axi_mcdma_0/M_AXIS_MM2S]
# Associate the new external stream interface with the pl_clk external
# port that actually drives it (pl_clk0, ~99.999MHz), so Vivado propagates
# the real frequency instead of defaulting FREQ_HZ to a mismatched 100MHz.
set_property CONFIG.ASSOCIATED_BUSIF {M_AXIS_MM2S} [get_bd_ports pl_clk]

# --- Audiocontroller: fixed-address BRAM (0x90050000, matching
# audioplayer_c.c's BRAM_BASE_ADDR/BRAM_SIZE) for simple software control
# (next-track/stop), via an AXI BRAM Controller + true dual-port BRAM.
create_bd_cell -type ip -vlnv xilinx.com:ip:blk_mem_gen:8.4 blk_mem_audiocontroller
set_property -dict [list \
  CONFIG.Memory_Type {True_Dual_Port_RAM} \
  CONFIG.Use_Byte_Write_Enable {true} \
  CONFIG.Byte_Size {9} \
  CONFIG.Write_Width_A {32} \
  CONFIG.Write_Depth_A {2048} \
  CONFIG.Write_Width_B {32} \
  CONFIG.Enable_B {Use_ENB_Pin} \
  CONFIG.Register_PortA_Output_of_Memory_Primitives {false} \
  CONFIG.Register_PortB_Output_of_Memory_Primitives {false} \
  CONFIG.Use_RSTA_Pin {true} \
  CONFIG.Use_RSTB_Pin {true} \
] [get_bd_cells blk_mem_audiocontroller]

create_bd_cell -type ip -vlnv xilinx.com:ip:axi_bram_ctrl:4.1 axi_bram_ctrl_audiocontroller
set_property -dict [list \
  CONFIG.SINGLE_PORT_BRAM {0} \
  CONFIG.DATA_WIDTH {32} \
] [get_bd_cells axi_bram_ctrl_audiocontroller]
connect_bd_intf_net [get_bd_intf_pins axi_bram_ctrl_audiocontroller/BRAM_PORTA] [get_bd_intf_pins blk_mem_audiocontroller/BRAM_PORTA]
connect_bd_intf_net [get_bd_intf_pins axi_bram_ctrl_audiocontroller/BRAM_PORTB] [get_bd_intf_pins blk_mem_audiocontroller/BRAM_PORTB]

apply_bd_automation -rule xilinx.com:bd_rule:axi4 -config { Clk_master {Auto} Clk_slave {Auto} Clk_xbar {Auto} Master {/zynq_ultra_ps_e_0/M_AXI_HPM0_FPD} Slave {/axi_bram_ctrl_audiocontroller/S_AXI} ddr_seg {Auto} intc_ip {Auto} master_apm {0}} [get_bd_intf_pins axi_bram_ctrl_audiocontroller/S_AXI]

# --- Expose pl_clk1 (mclk) and both domains' peripheral resets at the
# top level, for the demux + i2s2 engine RTL outside the BD.
create_bd_port -dir O -type clk mclk
connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_clk1] [get_bd_ports mclk]
create_bd_port -dir O -type rst peripheral_aresetn_100
connect_bd_net [get_bd_pins proc_sys_reset_100/peripheral_aresetn] [get_bd_ports peripheral_aresetn_100]
create_bd_port -dir O -type rst peripheral_aresetn_mclk
connect_bd_net [get_bd_pins proc_sys_reset_mclk/peripheral_aresetn] [get_bd_ports peripheral_aresetn_mclk]

validate_bd_design
save_bd_design

puts "--- address segments ---"
foreach s [get_bd_addr_segs] { puts "$s -> [get_property OFFSET $s] / [get_property RANGE $s]" }

close_project
puts "EXTEND_BD_DONE"
