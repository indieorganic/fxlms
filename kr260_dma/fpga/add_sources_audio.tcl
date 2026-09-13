set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_audio/kr260_audio.xpr

add_files -norecurse [list \
  /data/fxlms/kr260_dma/fpga/rtl/kr260_top.sv \
  /data/fxlms/kr260_dma/fpga/rtl/kr260_audio_ctrl_regs.sv \
  /data/fxlms/kr260_dma/fpga/rtl/i2s_record_stream.sv \
  /data/fxlms/kr260_dma/fpga/rtl/i2s_playback_stream.sv \
  /data/fxlms/kr260_dma/fpga/rtl/audio_cdc_fifo.sv \
  /data/fxlms/kr260_dma/fpga/rtl/audio_dac_cdc_upsample.sv \
  /data/fxlms/kr260_dma/fpga/rtl/audio_clk_gen.sv \
  /data/fxlms/kr260_dma/fpga/rtl/i2s_rx.sv \
  /data/fxlms/kr260_dma/fpga/rtl/i2s_tx.sv \
  /data/fxlms/kr260_dma/fpga/rtl/dma_reset_ctrl.sv \
]
update_compile_order -fileset sources_1
set_property top kr260_top [current_fileset]
update_compile_order -fileset sources_1

close_project
puts "ADD_SOURCES_AUDIO_DONE"
