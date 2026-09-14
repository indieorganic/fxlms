set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_fxlms/kr260_fxlms.xpr

reset_run synth_1
launch_runs synth_1 -jobs 12
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] != "100%"} {
  puts "SYNTH_FAILED"
  close_project
  exit 1
}
puts "SYNTH_OK"
open_run synth_1
report_utilization -file /data/fxlms/kr260_dma/fpga/synth_only_util.rpt
close_project
puts "SYNTH_ONLY_DONE"
