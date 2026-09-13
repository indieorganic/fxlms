set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_dma/kr260_dma.xpr

# ila_pl_clk: probes the MCDMA stream + channel-split handshakes in the
# pl_clk (~100MHz) domain, to see whether axi_mcdma_0 ever actually
# drives M_AXIS_MM2S, and whether axis_mcdma_channel_split's per-channel
# outputs get backpressured.
create_ip -vlnv xilinx.com:ip:ila:6.2 -module_name ila_pl_clk -dir /data/fxlms/kr260_dma/fpga/kr260_dma/kr260_dma.srcs/sources_1/ip
set_property -dict [list \
  CONFIG.C_NUM_OF_PROBES {8} \
  CONFIG.C_DATA_DEPTH {4096} \
  CONFIG.C_PROBE0_WIDTH {1} \
  CONFIG.C_PROBE1_WIDTH {1} \
  CONFIG.C_PROBE2_WIDTH {1} \
  CONFIG.C_PROBE3_WIDTH {4} \
  CONFIG.C_PROBE4_WIDTH {1} \
  CONFIG.C_PROBE5_WIDTH {1} \
  CONFIG.C_PROBE6_WIDTH {1} \
  CONFIG.C_PROBE7_WIDTH {1} \
] [get_ips ila_pl_clk]
# probe0=peripheral_aresetn_100 probe1=mm2s_tvalid probe2=mm2s_tready
# probe3=mm2s_tdest probe4=ch0_pl_tvalid probe5=ch0_pl_tready
# probe6=ch1_pl_tvalid probe7=ch1_pl_tready

# ila_mclk: probes the mclk (~24.576MHz) domain -- is clk_wiz_audio
# actually locked, is the mclk reset released, and do the CDC FIFOs'
# read sides / i2s2 engines ever see valid data.
create_ip -vlnv xilinx.com:ip:ila:6.2 -module_name ila_mclk -dir /data/fxlms/kr260_dma/fpga/kr260_dma/kr260_dma.srcs/sources_1/ip
set_property -dict [list \
  CONFIG.C_NUM_OF_PROBES {6} \
  CONFIG.C_DATA_DEPTH {4096} \
  CONFIG.C_PROBE0_WIDTH {1} \
  CONFIG.C_PROBE1_WIDTH {1} \
  CONFIG.C_PROBE2_WIDTH {1} \
  CONFIG.C_PROBE3_WIDTH {1} \
  CONFIG.C_PROBE4_WIDTH {1} \
  CONFIG.C_PROBE5_WIDTH {1} \
] [get_ips ila_mclk]
# probe0=mclk_locked probe1=peripheral_aresetn_mclk probe2=ch0_mclk_tvalid
# probe3=ch0_mclk_tready probe4=ch1_mclk_tvalid probe5=ch1_mclk_tready

generate_target all [get_ips ila_pl_clk]
generate_target all [get_ips ila_mclk]

close_project
puts "CREATE_ILA_DONE"
