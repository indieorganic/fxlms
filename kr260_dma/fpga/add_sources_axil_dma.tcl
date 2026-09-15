open_project /data/fxlms/kr260_dma/fpga/kr260_axil_dma/kr260_axil_dma.xpr

add_files -norecurse [list \
  /data/fxlms/kr260_dma/fpga/rtl/kr260_axil_dma_top.sv \
  /data/fxlms/kr260_dma/fpga/rtl/fxlms_pkg.sv \
  /data/fxlms/kr260_dma/fpga/rtl/fxlms_core_arbiter.sv \
  /data/fxlms/kr260_dma/fpga/rtl/fxlms_live_stream.sv \
  /data/fxlms/kr260_dma/fpga/rtl/anc_fxlms_24k_bram.sv \
  /data/fxlms/kr260_dma/fpga/rtl/nlms_gain_div_q23.sv \
  /data/fxlms/kr260_dma/fpga/rtl/udiv64_seq.sv \
  /data/fxlms/kr260_dma/fpga/rtl/audio_output_stage.sv \
  /data/fxlms/kr260_dma/fpga/rtl/audio_fault_monitor.sv \
  /data/fxlms/kr260_dma/fpga/rtl/peak_meter.sv \
  /data/fxlms/kr260_dma/fpga/rtl/audio_cdc_fifo.sv \
  /data/fxlms/kr260_dma/fpga/rtl/audio_dac_cdc_upsample.sv \
  /data/fxlms/kr260_dma/fpga/rtl/audio_clk_gen.sv \
  /data/fxlms/kr260_dma/fpga/rtl/i2s_rx.sv \
  /data/fxlms/kr260_dma/fpga/rtl/i2s_tx.sv \
  /data/fxlms/kr260_dma/fpga/rtl/i2s_playback_stream.sv \
  /data/fxlms/kr260_dma/fpga/rtl/i2s_record_stream.sv \
  /data/fxlms/kr260_dma/fpga/rtl/dma_reset_ctrl.sv \
  /data/fxlms/kr260_dma/fpga/rtl/secondary_path_fir.sv \
  /data/fxlms/kr260_dma/fpga/rtl/fxlms_closed_loop_stream.sv \
  /data/fxlms/kr260_dma/fpga/rtl/axil_phase4_bridge.sv \
]
set_property top kr260_axil_dma_top [current_fileset]
set old_xdc [get_files -quiet */kr260_axil.xdc]
if {[llength $old_xdc] != 0} { remove_files $old_xdc }
add_files -fileset constrs_1 -norecurse /data/fxlms/kr260_dma/fpga/kr260_axil_dma.xdc
update_compile_order -fileset sources_1
close_project
puts "ADD_SOURCES_AXIL_DMA_DONE"
