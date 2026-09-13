set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_dma/kr260_dma.xpr
open_bd_design [get_files kria_starter_kit.bd]
generate_target all [get_files kria_starter_kit.bd]
make_wrapper -files [get_files kria_starter_kit.bd] -top
close_bd_design [current_bd_design]
close_project
puts "GEN_WRAPPER_DONE"
