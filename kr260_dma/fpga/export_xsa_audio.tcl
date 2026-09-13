set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_audio/kr260_audio.xpr
open_run impl_1
write_hw_platform -fixed -include_bit -force /data/fxlms/kr260_dma/fpga/kr260_audio_top.xsa
close_project
puts "EXPORT_XSA_AUDIO_DONE"
