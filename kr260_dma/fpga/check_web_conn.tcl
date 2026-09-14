open_project /data/fxlms/kr260_dma/fpga/kr260_fxlms/kr260_fxlms.xpr
open_bd_design [get_files kria_fxlms_kit.bd]
puts "const_web_lo width: [get_property CONFIG.CONST_WIDTH [get_bd_cells const_web_lo]]"
puts "const_hi width: [get_property CONFIG.CONST_WIDTH [get_bd_cells const_hi]]"
puts "const_dinb_zero width: [get_property CONFIG.CONST_WIDTH [get_bd_cells const_dinb_zero]]"
set net [get_bd_nets -of_objects [get_bd_pins blk_mem_ctrl/web]]
puts "net on blk_mem_ctrl/web: $net"
foreach p [get_bd_pins -of_objects $net] { puts "  pin: $p" }
close_project
