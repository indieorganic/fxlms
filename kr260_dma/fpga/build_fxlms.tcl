set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_fxlms/kr260_fxlms.xpr

if {[llength [get_files -quiet kr260_fxlms.xdc]] == 0} {
  add_files -fileset constrs_1 -norecurse /data/fxlms/kr260_dma/fpga/kr260_fxlms.xdc
}
set_property STEPS.WRITE_BITSTREAM.ARGS.BIN_FILE true [get_runs impl_1]

reset_run synth_1
launch_runs synth_1 -jobs 12
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] != "100%"} {
  puts "SYNTH_FAILED"
  close_project
  exit 1
}
puts "SYNTH_OK"

reset_run impl_1
launch_runs impl_1 -to_step write_bitstream -jobs 12
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] != "100%"} {
  puts "IMPL_FAILED"
  close_project
  exit 1
}
puts "IMPL_OK"

open_run impl_1
write_hw_platform -fixed -include_bit -force /data/fxlms/kr260_dma/fpga/kr260_fxlms_top.xsa
close_project
puts "BUILD_FXLMS_DONE"
