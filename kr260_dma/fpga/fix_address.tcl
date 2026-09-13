set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_dma/kr260_dma.xpr
open_bd_design [get_files kria_starter_kit.bd]

set seg [get_bd_addr_segs /zynq_ultra_ps_e_0/Data/SEG_axi_bram_ctrl_audiocontroller_Mem0]
delete_bd_objs $seg
create_bd_addr_seg -range 0x2000 -offset 0x90050000 \
  [get_bd_addr_spaces zynq_ultra_ps_e_0/Data] \
  [get_bd_addr_segs axi_bram_ctrl_audiocontroller/S_AXI/Mem0] \
  SEG_axi_bram_ctrl_audiocontroller_Mem0

validate_bd_design
save_bd_design

puts "--- address segments (final) ---"
foreach s [get_bd_addr_segs] { puts "$s -> [get_property OFFSET $s] / [get_property RANGE $s]" }

close_project
puts "FIX_ADDRESS_DONE"
