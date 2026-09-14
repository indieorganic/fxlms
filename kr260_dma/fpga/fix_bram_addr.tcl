set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_fxlms/kr260_fxlms.xpr
open_bd_design [get_files kria_fxlms_kit.bd]

# apply_bd_automation defaulted both axi_bram_ctrl instances into the first
# 64KB of M_AXI_HPM0_FPD's 0xA0000000 aperture (0xA0000000/0xA0002000),
# which collides with the KR260 board's own boot device tree's baked-in
# "fabric@a0000000" generic-uio placeholder (reg 0xa0000000/0x10000) --
# the exact same class of conflict axi_dma_0 hit in the kr260_audio design.
# Move both 8K windows to start at 0xA0010000 instead.
foreach {name offset} {ctrl 0xA0010000 status 0xA0012000} {
  set old_seg [get_bd_addr_segs -quiet -of_objects [get_bd_intf_pins axi_bram_ctrl_${name}/S_AXI]]
  set range [get_property RANGE $old_seg]
  set seg_name [get_property NAME $old_seg]
  set space [lindex [get_bd_addr_spaces -of_objects [get_bd_intf_pins zynq_ultra_ps_e_0/M_AXI_HPM0_FPD]] 0]
  if {$old_seg ne ""} { delete_bd_objs $old_seg }
  create_bd_addr_seg -range $range -offset $offset \
    $space \
    [get_bd_addr_segs axi_bram_ctrl_${name}/S_AXI/Mem0] \
    $seg_name
}

validate_bd_design
save_bd_design
close_project
puts "FIX_BRAM_ADDR_DONE"
