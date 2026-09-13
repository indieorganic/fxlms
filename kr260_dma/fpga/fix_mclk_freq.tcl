set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_dma/kr260_dma.xpr
open_bd_design [get_files kria_starter_kit.bd]

set ps [get_bd_cells zynq_ultra_ps_e_0]

# i2s2_axis_engine.sv's MCLK IS its axis_clk directly (no internal
# divider) and LRCK = axis_clk/512 (see that file: mclk=axis_clk,
# lrck=count[8]). For 48kHz (matching sw/audioplayer_c.c's
# AUDIO_SAMPLE_RATE), axis_clk must be 48000*512 = 24.576MHz, not the
# 12.288MHz (256*48kHz) this was previously mis-set to -- that ratio
# would have been correct for the fxlms project's own from-scratch
# audio_clk_gen.sv, but not for this reused, differently-architected
# Digilent-derived engine.
set_property CONFIG.PSU__CRL_APB__PL1_REF_CTRL__FREQMHZ {24.576} $ps

validate_bd_design
save_bd_design
puts "actual PL1 freq: [get_property CONFIG.PSU__CRL_APB__PL1_REF_CTRL__ACT_FREQMHZ $ps]"
close_project
puts "FIX_MCLK_DONE"
