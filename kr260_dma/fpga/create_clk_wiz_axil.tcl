set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_axil/kr260_axil.xpr

# Identical to create_clk_wiz_fxlms.tcl's clk_wiz_audio -- same 25MHz
# oscillator, same exact 2:1 ratio (audio_dac_cdc_upsample.sv relies on
# it). See that script's comments for the D/M/O derivation.
create_ip -vlnv xilinx.com:ip:clk_wiz:6.0 -module_name clk_wiz_audio -dir /data/fxlms/kr260_dma/fpga/kr260_axil/kr260_axil.srcs/sources_1/ip
set_property -dict [list \
  CONFIG.PRIM_IN_FREQ {25.000} \
  CONFIG.PRIM_SOURCE {Single_ended_clock_capable_pin} \
  CONFIG.RESET_PORT {resetn} \
  CONFIG.RESET_TYPE {ACTIVE_LOW} \
] [get_ips clk_wiz_audio]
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
puts "CREATE_CLK_WIZ_AXIL_DONE"
