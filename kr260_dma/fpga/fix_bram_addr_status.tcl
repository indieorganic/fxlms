open_project /data/fxlms/kr260_dma/fpga/kr260_fxlms/kr260_fxlms.xpr
open_bd_design [get_files kria_fxlms_kit.bd]

foreach seg [get_bd_addr_segs -quiet /zynq_ultra_ps_e_0/Data/SEG_axi_bram_ctrl_status_*] {
  delete_bd_objs $seg
}
set space [lindex [get_bd_addr_spaces -of_objects [get_bd_intf_pins zynq_ultra_ps_e_0/M_AXI_HPM0_FPD]] 0]
create_bd_addr_seg -range 0x2000 -offset 0xA0012000 \
  $space \
  [get_bd_addr_segs axi_bram_ctrl_status/S_AXI/Mem0] \
  SEG_axi_bram_ctrl_status_Mem0

validate_bd_design
save_bd_design
close_project
puts "FIX_BRAM_ADDR_STATUS_DONE"
