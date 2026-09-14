set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_axil/kr260_axil.xpr
open_bd_design [get_files kria_axil_kit.bd]

# The previous pass's make_bd_pins_external silently no-op'd on these --
# all are INPUT pins that had just been freed from a deleted xlconstant
# driver, apparently leaving a stale, driverless net object behind that
# blocked the command (only the plain OUTPUT pins, which never had any
# net at all, were externalized correctly). Explicitly disconnect first.
set input_pins {
  shat_read_data busy audio_clk_locked
  adc_fifo_overflow adc_fifo_underflow dac_fifo_overflow dac_fifo_underflow
  live_faults adc_peak_q23 dac_peak_q23 id_completed capture_drop_count
}
foreach p $input_pins {
  set pin [get_bd_pins kr260_axil_regs_0/$p]
  set net [get_bd_nets -quiet -of_objects $pin]
  if {$net ne ""} { delete_bd_objs $net }
}
foreach p $input_pins {
  make_bd_pins_external -name $p [get_bd_pins kr260_axil_regs_0/$p]
}

validate_bd_design
save_bd_design
close_project
puts "FIX_EXPOSE_INPUTS_DONE"
