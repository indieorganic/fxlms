set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]

# Clone the validated AXI-Lite project so the PS, clock wizard, register IP,
# and generated device-tree-visible AXI-Lite peripheral retain the same
# addresses and UIO contract. The following scripts then add only the DMA
# and legacy audio-GPIO resources.
open_project /data/fxlms/kr260_dma/fpga/kr260_axil/kr260_axil.xpr
save_project_as -force /data/fxlms/kr260_dma/fpga/kr260_axil_dma/kr260_axil_dma.xpr
close_project

source /data/fxlms/kr260_dma/fpga/extend_bd_axil_dma.tcl
source /data/fxlms/kr260_dma/fpga/add_sources_axil_dma.tcl

open_project /data/fxlms/kr260_dma/fpga/kr260_axil_dma/kr260_axil_dma.xpr
open_bd_design [get_files kria_axil_kit.bd]
generate_target all [get_files kria_axil_kit.bd]
make_wrapper -files [get_files kria_axil_kit.bd] -top
close_bd_design [current_bd_design]
close_project
puts "CREATE_AXIL_DMA_PROJECT_DONE"
