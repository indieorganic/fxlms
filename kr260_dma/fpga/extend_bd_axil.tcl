set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_axil/kr260_axil.xpr
open_bd_design [get_files kria_axil_kit.bd]

set ps [get_bd_cells zynq_ultra_ps_e_0]

# M_AXI_HPM0_LPD (PSU__USE__M_AXI_GP2), not M_AXI_HPM0_FPD/HPM1_FPD: a
# categorically different PS master port from every previous control-
# register attempt in this project (kr260_audio_ctrl_regs.sv, and this
# project's own kr260_fxlms_regs_bridge.sv, both used the FPD masters via
# GP0/GP1). See docs/kr260_axil_live_anc_port.md for why -- modeled on
# /data/m55/fpga_min/fpga/m55_2G's zu15_ps design, a real-silicon-proven
# pattern for a hand-written AXI4-Lite control register slave.
set_property -dict [list \
  CONFIG.PSU__USE__M_AXI_GP2 {1} \
  CONFIG.PSU__MAXIGP2__DATA_WIDTH {32} \
] $ps

# axi_interconnect (not axi_bram_ctrl, not smartconnect automation): S00
# side on the PS's own M_AXI_HPM0_LPD / pl_clk0, M00 side on a separately
# named external clock port (M00_ACLK_0/M00_ARESETN_0), tied to pl_clk at
# the RTL top level (kr260_axil_top.sv) -- same net as S00 for now, but
# kept as a genuinely distinct BD-level net so the interconnect's own
# advanced-options clock-domain-crossing logic (axi_clock_converter +
# axi_protocol_converter, auto-inserted as internal s00_couplers/auto_cc
# and auto_pc sub-cells) stays in place, matching the reference design.
# This makes swapping in a real, different register clock later a
# one-line top-level rewire instead of a BD redesign.
create_bd_cell -type ip -vlnv xilinx.com:ip:axi_interconnect:2.1 axi_interconnect_lpd
set_property -dict [list \
  CONFIG.ENABLE_ADVANCED_OPTIONS {1} \
  CONFIG.NUM_MI {1} \
] [get_bd_cells axi_interconnect_lpd]

connect_bd_intf_net [get_bd_intf_pins zynq_ultra_ps_e_0/M_AXI_HPM0_LPD] [get_bd_intf_pins axi_interconnect_lpd/S00_AXI]

# The M00 side is the AXI4-Lite side our own register module (RTL, outside
# this BD) will see -- declare it AXI4LITE so Vivado's auto_pc coupler does
# the AXI4->AXI4-Lite conversion (drops burst/ID fields), exactly as in
# the reference design.
make_bd_intf_pins_external -name M_AXI [get_bd_intf_pins axi_interconnect_lpd/M00_AXI]
set_property CONFIG.PROTOCOL {AXI4LITE} [get_bd_intf_ports M_AXI]

create_bd_port -dir I -type clk -freq_hz 99999001 M00_ACLK_0
create_bd_port -dir I -type rst M00_ARESETN_0
set_property CONFIG.POLARITY {ACTIVE_LOW} [get_bd_ports M00_ARESETN_0]
set_property -dict [list \
  CONFIG.ASSOCIATED_BUSIF {M_AXI} \
  CONFIG.ASSOCIATED_RESET {M00_ARESETN_0} \
] [get_bd_ports M00_ACLK_0]

connect_bd_net [get_bd_ports M00_ACLK_0] [get_bd_pins axi_interconnect_lpd/M00_ACLK]
connect_bd_net [get_bd_ports M00_ARESETN_0] [get_bd_pins axi_interconnect_lpd/M00_ARESETN]

# S00 side + the interconnect's own shared ACLK/ARESETN: pl_clk0/pl_resetn0
# via a dedicated proc_sys_reset, matching the reference exactly.
create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 proc_sys_reset_lpd
connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_clk0] [get_bd_pins proc_sys_reset_lpd/slowest_sync_clk]
connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_resetn0] [get_bd_pins proc_sys_reset_lpd/ext_reset_in]

connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_clk0] \
  [get_bd_pins axi_interconnect_lpd/ACLK] \
  [get_bd_pins axi_interconnect_lpd/S00_ACLK] \
  [get_bd_pins zynq_ultra_ps_e_0/maxihpm0_lpd_aclk]
connect_bd_net [get_bd_pins proc_sys_reset_lpd/peripheral_aresetn] \
  [get_bd_pins axi_interconnect_lpd/ARESETN] \
  [get_bd_pins axi_interconnect_lpd/S00_ARESETN]

assign_bd_address -offset 0x80000000 -range 0x1000 [get_bd_addr_segs {M_AXI/Reg}]

validate_bd_design
save_bd_design
close_project
puts "EXTEND_BD_AXIL_DONE"
