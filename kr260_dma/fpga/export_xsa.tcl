set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_dma/kr260_dma.xpr
if {[get_property PROGRESS [get_runs impl_1]] != "100%"} {
  puts "ERROR: impl_1 not complete, cannot export XSA"
  exit 1
}
open_run impl_1
write_hw_platform -fixed -include_bit -force /data/fxlms/kr260_dma/fpga/kr260_top.xsa
close_project
puts "XSA_EXPORT_DONE"
