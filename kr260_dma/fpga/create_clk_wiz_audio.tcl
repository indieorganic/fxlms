set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_dma/kr260_dma.xpr

create_ip -name clk_wiz -vendor xilinx.com -library ip -version 6.0 -module_name clk_wiz_audio
set ip [get_ips clk_wiz_audio]
set_property -dict [list \
  CONFIG.PRIM_IN_FREQ {25.000} \
  CONFIG.PRIM_SOURCE {Single_ended_clock_capable_pin} \
  CONFIG.CLK_OUT1_PORT {mclk} \
  CONFIG.RESET_PORT {resetn} \
  CONFIG.RESET_TYPE {ACTIVE_LOW} \
] $ip
set_property CONFIG.OVERRIDE_MMCM {true} $ip
set_property -dict [list \
  CONFIG.MMCM_DIVCLK_DIVIDE {2} \
  CONFIG.MMCM_CLKFBOUT_MULT_F {123.125} \
] $ip
set_property CONFIG.MMCM_CLKOUT0_DIVIDE_F {62.625} $ip
add_files -norecurse -fileset sources_1 [list /data/fxlms/kr260_dma/fpga/rtl/kr260_top.sv]
update_compile_order -fileset sources_1
generate_target {instantiation_template synthesis simulation} $ip
export_ip_user_files -of_objects $ip -no_script -sync -force -quiet
puts "IP_OUTPUT_DIR: [get_property IP_OUTPUT_DIR $ip]"
close_project
puts "CREATE_CLK_WIZ_AUDIO_DONE"
