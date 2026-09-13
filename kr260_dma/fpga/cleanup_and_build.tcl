set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_dma/kr260_dma.xpr
open_bd_design [get_files kria_starter_kit.bd]

# M_AXI_HPM0_FPD is now dangling (nothing left uses it after moving
# axi_mcdma_0's S_AXI_LITE to HPM1_FPD) -- disable it to avoid carrying
# a stray unused PS master port.
set_property CONFIG.PSU__USE__M_AXI_GP0 {0} [get_bd_cells zynq_ultra_ps_e_0]

validate_bd_design
save_bd_design
close_project

open_project /data/fxlms/kr260_dma/fpga/kr260_dma/kr260_dma.xpr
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
write_hw_platform -fixed -include_bit -force /data/fxlms/kr260_dma/fpga/kr260_top.xsa
close_project
puts "CLEANUP_AND_BUILD_DONE"
