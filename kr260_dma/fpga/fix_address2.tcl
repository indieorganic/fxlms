set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_dma/kr260_dma.xpr
open_bd_design [get_files kria_starter_kit.bd]

set ps [get_bd_cells zynq_ultra_ps_e_0]

# 0x90050000 is outside M_AXI_HPM0_FPD's reachable apertures. Remove the
# audiocontroller BRAM ctrl (and whatever automation inserted for its
# path) and recreate its connection via M_AXI_HPM0_LPD instead, which the
# tutorial's own design used for exactly this reason.
delete_bd_objs [get_bd_cells axi_bram_ctrl_audiocontroller] [get_bd_cells blk_mem_audiocontroller]

set_property CONFIG.PSU__USE__M_AXI_GP2 {1} $ps

create_bd_cell -type ip -vlnv xilinx.com:ip:blk_mem_gen:8.4 blk_mem_audiocontroller
set_property -dict [list \
  CONFIG.Memory_Type {True_Dual_Port_RAM} \
  CONFIG.Use_Byte_Write_Enable {true} \
  CONFIG.Byte_Size {8} \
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

apply_bd_automation -rule xilinx.com:bd_rule:axi4 -config { Clk_master {Auto} Clk_slave {Auto} Clk_xbar {Auto} Master {/zynq_ultra_ps_e_0/M_AXI_HPM0_LPD} Slave {/axi_bram_ctrl_audiocontroller/S_AXI} ddr_seg {Auto} intc_ip {New AXI Interconnect} master_apm {0}} [get_bd_intf_pins axi_bram_ctrl_audiocontroller/S_AXI]

validate_bd_design
puts "--- apertures for M_AXI_HPM0_LPD before address fix ---"
foreach s [get_bd_addr_segs -of_objects [get_bd_intf_pins zynq_ultra_ps_e_0/M_AXI_HPM0_LPD]] { puts $s }

set seg [get_bd_addr_segs -quiet /zynq_ultra_ps_e_0/Data*/SEG_axi_bram_ctrl_audiocontroller_Mem0]
if {$seg ne ""} { delete_bd_objs $seg }
set space [lindex [get_bd_addr_spaces -of_objects [get_bd_intf_pins zynq_ultra_ps_e_0/M_AXI_HPM0_LPD]] 0]
puts "space: $space"
create_bd_addr_seg -range 0x2000 -offset 0x90050000 \
  $space \
  [get_bd_addr_segs axi_bram_ctrl_audiocontroller/S_AXI/Mem0] \
  SEG_axi_bram_ctrl_audiocontroller_Mem0

validate_bd_design
save_bd_design

puts "--- address segments (final) ---"
foreach s [get_bd_addr_segs] { puts "$s -> [get_property OFFSET $s] / [get_property RANGE $s]" }

close_project
puts "FIX_ADDRESS2_DONE"
