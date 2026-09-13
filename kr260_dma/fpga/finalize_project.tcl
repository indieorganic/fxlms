set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_dma/kr260_dma.xpr

add_files -norecurse -fileset sources_1 [list \
  /data/fxlms/kr260_dma/fpga/rtl/audio_cdc_fifo.sv \
  /data/fxlms/kr260_dma/fpga/rtl/axis_cdc_fifo.sv \
  /data/fxlms/kr260_dma/fpga/rtl/axis_mcdma_channel_split.sv \
  /data/fxlms/kr260_dma/fpga/rtl/i2s2_axis_engine.sv \
  /data/fxlms/kr260_dma/fpga/rtl/kr260_top.sv \
]
add_files -norecurse -fileset constrs_1 [list /data/fxlms/kr260_dma/fpga/kr260_top.xdc]
update_compile_order -fileset sources_1
set_property top kr260_top [current_fileset]
update_compile_order -fileset sources_1

puts "--- compile order ---"
foreach f [get_files -compile_order sources -used_in synthesis] { puts $f }

close_project
puts "FINALIZE_DONE"
