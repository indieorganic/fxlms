set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_fxlms/kr260_fxlms.xpr
open_bd_design [get_files kria_fxlms_kit.bd]

set ps [get_bd_cells zynq_ultra_ps_e_0]

# M_AXI_HPM0_FPD, not M_AXI_HPM1_FPD: the earlier kr260_audio design's own
# history (extend_bd_audio.tcl) tried HPM1_FPD first and it generated a
# spurious "PL1"/clocking1 device-tree node that was never actually enabled
# by the boot firmware -- rerouting to HPM0_FPD (PSU__USE__M_AXI_GP0) was
# part of the fix for the hard hangs that design hit. Going straight to
# HPM0_FPD here from the start.
set_property -dict [list \
  CONFIG.PSU__USE__M_AXI_GP0 {1} \
] $ps

# CTRL_BRAM: PS writes config words via axi_bram_ctrl; kr260_fxlms_top.sv's
# kr260_fxlms_regs_bridge.sv reads the other (native) port, round-robin,
# every word every ~16 cycles. STATUS_BRAM is the mirror image (bridge
# writes, PS reads). See docs/kr260_fxlms_live_anc_port.md -- deliberately
# NOT a custom AXI4-Lite slave, since one hard-hung this exact board on
# every access in the earlier kr260_audio_ctrl_regs.sv attempt.
foreach {name} {ctrl status} {
  create_bd_cell -type ip -vlnv xilinx.com:ip:blk_mem_gen:8.4 blk_mem_${name}
  set_property -dict [list \
    CONFIG.Memory_Type {True_Dual_Port_RAM} \
    CONFIG.Use_Byte_Write_Enable {false} \
    CONFIG.Write_Width_A {32} \
    CONFIG.Write_Depth_A {512} \
    CONFIG.Write_Width_B {32} \
    CONFIG.Enable_B {Use_ENB_Pin} \
    CONFIG.Register_PortA_Output_of_Memory_Primitives {false} \
    CONFIG.Register_PortB_Output_of_Memory_Primitives {false} \
    CONFIG.Use_RSTA_Pin {false} \
    CONFIG.Use_RSTB_Pin {false} \
  ] [get_bd_cells blk_mem_${name}]

  create_bd_cell -type ip -vlnv xilinx.com:ip:axi_bram_ctrl:4.1 axi_bram_ctrl_${name}
  set_property -dict [list \
    CONFIG.SINGLE_PORT_BRAM {0} \
    CONFIG.DATA_WIDTH {32} \
  ] [get_bd_cells axi_bram_ctrl_${name}]
  connect_bd_intf_net [get_bd_intf_pins axi_bram_ctrl_${name}/BRAM_PORTA] [get_bd_intf_pins blk_mem_${name}/BRAM_PORTA]
  connect_bd_intf_net [get_bd_intf_pins axi_bram_ctrl_${name}/BRAM_PORTB] [get_bd_intf_pins blk_mem_${name}/BRAM_PORTB]

  apply_bd_automation -rule xilinx.com:bd_rule:axi4 -config { Clk_master {Auto} Clk_slave {Auto} Clk_xbar {Auto} Master {/zynq_ultra_ps_e_0/M_AXI_HPM0_FPD} Slave {/axi_bram_ctrl_${name}/S_AXI} ddr_seg {Auto} intc_ip {Auto} master_apm {0}} [get_bd_intf_pins axi_bram_ctrl_${name}/S_AXI]
}

# blk_mem_ctrl's Port B is read-only from the fabric side (kr260_top's
# bridge never writes it): tie WEB low, ENB high. blk_mem_status's Port B
# is write-only from the fabric side: tie WEB and ENB both high. Both
# clkb's come from pl_clk (same clock the bridge module and axi_bram_ctrl
# both already run on -- no CDC anywhere on this interface).
create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 const_web_lo
set_property -dict [list CONFIG.CONST_VAL {0} CONFIG.CONST_WIDTH {1}] [get_bd_cells const_web_lo]
create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 const_hi
set_property -dict [list CONFIG.CONST_VAL {1} CONFIG.CONST_WIDTH {1}] [get_bd_cells const_hi]

connect_bd_net [get_bd_pins const_web_lo/dout] [get_bd_pins blk_mem_ctrl/web]
connect_bd_net [get_bd_pins const_hi/dout] [get_bd_pins blk_mem_ctrl/enb]
connect_bd_net [get_bd_pins const_hi/dout] [get_bd_pins blk_mem_status/web]
connect_bd_net [get_bd_pins const_hi/dout] [get_bd_pins blk_mem_status/enb]
connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_clk0] [get_bd_pins blk_mem_ctrl/clkb]
connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_clk0] [get_bd_pins blk_mem_status/clkb]

# blk_mem_ctrl's dinb is unused (read-only from the fabric side): tie to 0.
create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 const_dinb_zero
set_property -dict [list CONFIG.CONST_VAL {0} CONFIG.CONST_WIDTH {32}] [get_bd_cells const_dinb_zero]
connect_bd_net [get_bd_pins const_dinb_zero/dout] [get_bd_pins blk_mem_ctrl/dinb]

# Port B's remaining native pins external to the BD, for kr260_fxlms_top.sv.
make_bd_pins_external -name ctrl_bram_addrb [get_bd_pins blk_mem_ctrl/addrb]
make_bd_pins_external -name ctrl_bram_doutb [get_bd_pins blk_mem_ctrl/doutb]
make_bd_pins_external -name status_bram_addrb [get_bd_pins blk_mem_status/addrb]
make_bd_pins_external -name status_bram_dinb [get_bd_pins blk_mem_status/dinb]

validate_bd_design
save_bd_design
close_project
puts "EXTEND_BD_FXLMS_DONE"
