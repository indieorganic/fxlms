set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_audio/kr260_audio.xpr

# Two outputs at an exact 2:1 ratio from the external 25MHz oscillator,
# mirroring zu15mini's own audio_mmcm.sv (one clk_wiz_0, two outputs at
# exactly 2:1) but with D/M/O values solved for this board's 25MHz input
# instead of zu15mini's 100MHz X6 oscillator.
#
# MMCME4 only supports fractional divide on CLKOUT0 -- CLKOUT1-6 are
# integer-only -- so CLKOUT0 carries the higher (TX) rate with a .5
# fractional divide, and CLKOUT1 carries exactly double that divide value
# as a plain integer, guaranteeing an exact 2:1 ratio (audio_dac_cdc_
# upsample.sv relies on this) without needing fractional support on both.
# D=1, M=58.0 gives VCO=1450MHz; CLKOUT0=29.5 -> audio_clk_tx
# ~49.152542MHz (TX, ~48kHz LRCLK via audio_clk_gen.sv's /1024);
# CLKOUT1=59 -> audio_clk ~24.576271MHz (RX, ~24kHz LRCLK) -- ~0.001%
# off both targets.
create_ip -vlnv xilinx.com:ip:clk_wiz:6.0 -module_name clk_wiz_audio -dir /data/fxlms/kr260_dma/fpga/kr260_audio/kr260_audio.srcs/sources_1/ip
set_property -dict [list \
  CONFIG.PRIM_IN_FREQ {25.000} \
  CONFIG.PRIM_SOURCE {Single_ended_clock_capable_pin} \
  CONFIG.RESET_PORT {resetn} \
  CONFIG.RESET_TYPE {ACTIVE_LOW} \
] [get_ips clk_wiz_audio]
# CLKOUT2_USED gates NUM_OUT_CLKS/CLK_OUT2_PORT -- must be set first, in
# its own call, same class of ordering quirk as OVERRIDE_MMCM below.
set_property -dict [list CONFIG.CLKOUT2_USED {true}] [get_ips clk_wiz_audio]
set_property -dict [list \
  CONFIG.NUM_OUT_CLKS {2} \
  CONFIG.CLK_OUT1_PORT {audio_clk_tx} \
  CONFIG.CLK_OUT2_PORT {audio_clk} \
] [get_ips clk_wiz_audio]
set_property -dict [list CONFIG.OVERRIDE_MMCM {true}] [get_ips clk_wiz_audio]
set_property -dict [list \
  CONFIG.MMCM_DIVCLK_DIVIDE {1} \
  CONFIG.MMCM_CLKFBOUT_MULT_F {58.000} \
] [get_ips clk_wiz_audio]
set_property -dict [list CONFIG.MMCM_CLKOUT0_DIVIDE_F {29.500}] [get_ips clk_wiz_audio]
set_property -dict [list CONFIG.MMCM_CLKOUT1_DIVIDE {59}] [get_ips clk_wiz_audio]

generate_target all [get_ips clk_wiz_audio]
close_project
puts "CREATE_CLK_WIZ_AUDIO2_DONE"
