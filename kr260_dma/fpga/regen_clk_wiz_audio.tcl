set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_audio/kr260_audio.xpr
puts "NUM_OUT_CLKS: [get_property CONFIG.NUM_OUT_CLKS [get_ips clk_wiz_audio]]"
puts "CLKOUT2_USED: [get_property CONFIG.CLKOUT2_USED [get_ips clk_wiz_audio]]"
puts "CLK_OUT2_PORT: [get_property CONFIG.CLK_OUT2_PORT [get_ips clk_wiz_audio]]"
puts "CLKOUT1_DIVIDE: [get_property CONFIG.MMCM_CLKOUT1_DIVIDE [get_ips clk_wiz_audio]]"
generate_target -force all [get_ips clk_wiz_audio]
close_project
puts "REGEN_DONE"
