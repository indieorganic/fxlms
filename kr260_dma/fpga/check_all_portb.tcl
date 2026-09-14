open_project /data/fxlms/kr260_dma/fpga/kr260_fxlms/kr260_fxlms.xpr
open_bd_design [get_files kria_fxlms_kit.bd]
foreach inst {blk_mem_ctrl blk_mem_status} {
  foreach pin {addrb dinb doutb web enb clkb} {
    set net [get_bd_nets -quiet -of_objects [get_bd_pins $inst/$pin]]
    if {$net eq ""} {
      puts "$inst/$pin : NO NET (unconnected!)"
    } else {
      set srcs [get_bd_pins -quiet -of_objects $net -filter {DIR==O}]
      puts "$inst/$pin : net=$net driven_by=$srcs"
    }
  }
}
close_project
