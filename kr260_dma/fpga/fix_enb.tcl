open_project /data/fxlms/kr260_dma/fpga/kr260_fxlms/kr260_fxlms.xpr
open_bd_design [get_files kria_fxlms_kit.bd]

# enb on both blk_mem_gen Port Bs ended up unconnected after earlier
# validate_bd_design passes apparently reset it -- reconnect explicitly and
# verify before saving this time.
foreach inst {blk_mem_ctrl blk_mem_status} {
  set old_net [get_bd_nets -quiet -of_objects [get_bd_pins $inst/enb]]
  if {$old_net ne ""} { delete_bd_objs $old_net }
  connect_bd_net [get_bd_pins const_hi/dout] [get_bd_pins $inst/enb]
}

validate_bd_design

foreach inst {blk_mem_ctrl blk_mem_status} {
  set net [get_bd_nets -quiet -of_objects [get_bd_pins $inst/enb]]
  if {$net eq ""} {
    puts "ERROR: $inst/enb still unconnected after fix"
  } else {
    puts "OK: $inst/enb connected via $net"
  }
}

save_bd_design
close_project
puts "FIX_ENB_DONE"
