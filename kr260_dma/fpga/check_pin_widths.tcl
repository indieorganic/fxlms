open_project /data/fxlms/kr260_dma/fpga/kr260_fxlms/kr260_fxlms.xpr
open_bd_design [get_files kria_fxlms_kit.bd]
foreach pin {addrb doutb dinb web enb clkb} {
  set p [get_bd_pins blk_mem_ctrl/$pin]
  puts "blk_mem_ctrl/$pin : LEFT=[get_property LEFT $p] RIGHT=[get_property RIGHT $p]"
}
close_project
