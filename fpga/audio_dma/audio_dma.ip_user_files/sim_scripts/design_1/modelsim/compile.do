vlib modelsim_lib/work
vlib modelsim_lib/msim

vlib modelsim_lib/msim/xilinx_vip
vlib modelsim_lib/msim/xpm
vlib modelsim_lib/msim/axi_infrastructure_v1_1_0
vlib modelsim_lib/msim/axi_vip_v1_1_19
vlib modelsim_lib/msim/zynq_ultra_ps_e_vip_v1_0_19
vlib modelsim_lib/msim/xil_defaultlib
vlib modelsim_lib/msim/xlconstant_v1_1_9
vlib modelsim_lib/msim/lib_cdc_v1_0_3
vlib modelsim_lib/msim/proc_sys_reset_v5_0_16
vlib modelsim_lib/msim/smartconnect_v1_0
vlib modelsim_lib/msim/axi_register_slice_v2_1_33
vlib modelsim_lib/msim/axi_lite_ipif_v3_0_4
vlib modelsim_lib/msim/interrupt_control_v3_1_5
vlib modelsim_lib/msim/axi_gpio_v2_0_35
vlib modelsim_lib/msim/xlslice_v1_0_4
vlib modelsim_lib/msim/lib_pkg_v1_0_4
vlib modelsim_lib/msim/fifo_generator_v13_2_11
vlib modelsim_lib/msim/lib_fifo_v1_0_20
vlib modelsim_lib/msim/lib_srl_fifo_v1_0_4
vlib modelsim_lib/msim/axi_datamover_v5_1_35
vlib modelsim_lib/msim/axi_sg_v4_1_19
vlib modelsim_lib/msim/axi_dma_v7_1_34
vlib modelsim_lib/msim/xlconcat_v2_1_6

vmap xilinx_vip modelsim_lib/msim/xilinx_vip
vmap xpm modelsim_lib/msim/xpm
vmap axi_infrastructure_v1_1_0 modelsim_lib/msim/axi_infrastructure_v1_1_0
vmap axi_vip_v1_1_19 modelsim_lib/msim/axi_vip_v1_1_19
vmap zynq_ultra_ps_e_vip_v1_0_19 modelsim_lib/msim/zynq_ultra_ps_e_vip_v1_0_19
vmap xil_defaultlib modelsim_lib/msim/xil_defaultlib
vmap xlconstant_v1_1_9 modelsim_lib/msim/xlconstant_v1_1_9
vmap lib_cdc_v1_0_3 modelsim_lib/msim/lib_cdc_v1_0_3
vmap proc_sys_reset_v5_0_16 modelsim_lib/msim/proc_sys_reset_v5_0_16
vmap smartconnect_v1_0 modelsim_lib/msim/smartconnect_v1_0
vmap axi_register_slice_v2_1_33 modelsim_lib/msim/axi_register_slice_v2_1_33
vmap axi_lite_ipif_v3_0_4 modelsim_lib/msim/axi_lite_ipif_v3_0_4
vmap interrupt_control_v3_1_5 modelsim_lib/msim/interrupt_control_v3_1_5
vmap axi_gpio_v2_0_35 modelsim_lib/msim/axi_gpio_v2_0_35
vmap xlslice_v1_0_4 modelsim_lib/msim/xlslice_v1_0_4
vmap lib_pkg_v1_0_4 modelsim_lib/msim/lib_pkg_v1_0_4
vmap fifo_generator_v13_2_11 modelsim_lib/msim/fifo_generator_v13_2_11
vmap lib_fifo_v1_0_20 modelsim_lib/msim/lib_fifo_v1_0_20
vmap lib_srl_fifo_v1_0_4 modelsim_lib/msim/lib_srl_fifo_v1_0_4
vmap axi_datamover_v5_1_35 modelsim_lib/msim/axi_datamover_v5_1_35
vmap axi_sg_v4_1_19 modelsim_lib/msim/axi_sg_v4_1_19
vmap axi_dma_v7_1_34 modelsim_lib/msim/axi_dma_v7_1_34
vmap xlconcat_v2_1_6 modelsim_lib/msim/xlconcat_v2_1_6

vlog -work xilinx_vip -64 -incr -mfcu  -sv -L axi_vip_v1_1_19 -L smartconnect_v1_0 -L zynq_ultra_ps_e_vip_v1_0_19 -L xilinx_vip "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/hdl/axi4stream_vip_axi4streampc.sv" \
"/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/hdl/axi_vip_axi4pc.sv" \
"/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/hdl/xil_common_vip_pkg.sv" \
"/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/hdl/axi4stream_vip_pkg.sv" \
"/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/hdl/axi_vip_pkg.sv" \
"/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/hdl/axi4stream_vip_if.sv" \
"/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/hdl/axi_vip_if.sv" \
"/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/hdl/clk_vip_if.sv" \
"/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/hdl/rst_vip_if.sv" \

vlog -work xpm -64 -incr -mfcu  -sv -L axi_vip_v1_1_19 -L smartconnect_v1_0 -L zynq_ultra_ps_e_vip_v1_0_19 -L xilinx_vip "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"/data/tools/Xilinx/Vivado/2024.2/data/ip/xpm/xpm_cdc/hdl/xpm_cdc.sv" \
"/data/tools/Xilinx/Vivado/2024.2/data/ip/xpm/xpm_fifo/hdl/xpm_fifo.sv" \
"/data/tools/Xilinx/Vivado/2024.2/data/ip/xpm/xpm_memory/hdl/xpm_memory.sv" \

vcom -work xpm -64 -93  \
"/data/tools/Xilinx/Vivado/2024.2/data/ip/xpm/xpm_VCOMP.vhd" \

vlog -work axi_infrastructure_v1_1_0 -64 -incr -mfcu  "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl/axi_infrastructure_v1_1_vl_rfs.v" \

vlog -work axi_vip_v1_1_19 -64 -incr -mfcu  -sv -L axi_vip_v1_1_19 -L smartconnect_v1_0 -L zynq_ultra_ps_e_vip_v1_0_19 -L xilinx_vip "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/8c45/hdl/axi_vip_v1_1_vl_rfs.sv" \

vlog -work zynq_ultra_ps_e_vip_v1_0_19 -64 -incr -mfcu  -sv -L axi_vip_v1_1_19 -L smartconnect_v1_0 -L zynq_ultra_ps_e_vip_v1_0_19 -L xilinx_vip "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl/zynq_ultra_ps_e_vip_v1_0_vl_rfs.sv" \

vlog -work xil_defaultlib -64 -incr -mfcu  "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../bd/design_1/ip/design_1_zynq_ultra_ps_e_0_0/sim/design_1_zynq_ultra_ps_e_0_0_vip_wrapper.v" \

vlog -work xlconstant_v1_1_9 -64 -incr -mfcu  "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/e2d2/hdl/xlconstant_v1_1_vl_rfs.v" \

vlog -work xil_defaultlib -64 -incr -mfcu  "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_0/sim/bd_c31f_one_0.v" \

vcom -work lib_cdc_v1_0_3 -64 -93  \
"../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/2a4f/hdl/lib_cdc_v1_0_rfs.vhd" \

vcom -work proc_sys_reset_v5_0_16 -64 -93  \
"../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0831/hdl/proc_sys_reset_v5_0_vh_rfs.vhd" \

vcom -work xil_defaultlib -64 -93  \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_1/sim/bd_c31f_psr_aclk_0.vhd" \

vlog -work smartconnect_v1_0 -64 -incr -mfcu  -sv -L axi_vip_v1_1_19 -L smartconnect_v1_0 -L zynq_ultra_ps_e_vip_v1_0_19 -L xilinx_vip "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/sc_util_v1_0_vl_rfs.sv" \
"../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/3718/hdl/sc_switchboard_v1_0_vl_rfs.sv" \

vlog -work xil_defaultlib -64 -incr -mfcu  -sv -L axi_vip_v1_1_19 -L smartconnect_v1_0 -L zynq_ultra_ps_e_vip_v1_0_19 -L xilinx_vip "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_54/sim/bd_c31f_ar_la_in_swbd_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_55/sim/bd_c31f_r_la_in_swbd_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_56/sim/bd_c31f_aw_la_in_swbd_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_57/sim/bd_c31f_w_la_in_swbd_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_58/sim/bd_c31f_b_la_in_swbd_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_59/sim/bd_c31f_ar_la_out_swbd_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_60/sim/bd_c31f_r_la_out_swbd_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_61/sim/bd_c31f_aw_la_out_swbd_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_62/sim/bd_c31f_w_la_out_swbd_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_63/sim/bd_c31f_b_la_out_swbd_1.sv" \

vlog -work smartconnect_v1_0 -64 -incr -mfcu  -sv -L axi_vip_v1_1_19 -L smartconnect_v1_0 -L zynq_ultra_ps_e_vip_v1_0_19 -L xilinx_vip "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/sc_node_v1_0_vl_rfs.sv" \

vlog -work xil_defaultlib -64 -incr -mfcu  -sv -L axi_vip_v1_1_19 -L smartconnect_v1_0 -L zynq_ultra_ps_e_vip_v1_0_19 -L xilinx_vip "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_64/sim/bd_c31f_i_ar_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_65/sim/bd_c31f_i_r_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_66/sim/bd_c31f_i_aw_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_67/sim/bd_c31f_i_w_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_68/sim/bd_c31f_i_b_node_1.sv" \

vlog -work smartconnect_v1_0 -64 -incr -mfcu  -sv -L axi_vip_v1_1_19 -L smartconnect_v1_0 -L zynq_ultra_ps_e_vip_v1_0_19 -L xilinx_vip "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f49a/hdl/sc_mmu_v1_0_vl_rfs.sv" \

vlog -work xil_defaultlib -64 -incr -mfcu  -sv -L axi_vip_v1_1_19 -L smartconnect_v1_0 -L zynq_ultra_ps_e_vip_v1_0_19 -L xilinx_vip "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_69/sim/bd_c31f_s00_mmu_1.sv" \

vlog -work smartconnect_v1_0 -64 -incr -mfcu  -sv -L axi_vip_v1_1_19 -L smartconnect_v1_0 -L zynq_ultra_ps_e_vip_v1_0_19 -L xilinx_vip "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/2da8/hdl/sc_transaction_regulator_v1_0_vl_rfs.sv" \

vlog -work xil_defaultlib -64 -incr -mfcu  -sv -L axi_vip_v1_1_19 -L smartconnect_v1_0 -L zynq_ultra_ps_e_vip_v1_0_19 -L xilinx_vip "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_70/sim/bd_c31f_s00_transaction_regulator_1.sv" \

vlog -work smartconnect_v1_0 -64 -incr -mfcu  -sv -L axi_vip_v1_1_19 -L smartconnect_v1_0 -L zynq_ultra_ps_e_vip_v1_0_19 -L xilinx_vip "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/63ed/hdl/sc_si_converter_v1_0_vl_rfs.sv" \

vlog -work xil_defaultlib -64 -incr -mfcu  -sv -L axi_vip_v1_1_19 -L smartconnect_v1_0 -L zynq_ultra_ps_e_vip_v1_0_19 -L xilinx_vip "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_71/sim/bd_c31f_s00_si_converter_1.sv" \

vlog -work smartconnect_v1_0 -64 -incr -mfcu  -sv -L axi_vip_v1_1_19 -L smartconnect_v1_0 -L zynq_ultra_ps_e_vip_v1_0_19 -L xilinx_vip "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/cef3/hdl/sc_axi2sc_v1_0_vl_rfs.sv" \

vlog -work xil_defaultlib -64 -incr -mfcu  -sv -L axi_vip_v1_1_19 -L smartconnect_v1_0 -L zynq_ultra_ps_e_vip_v1_0_19 -L xilinx_vip "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_72/sim/bd_c31f_s00_axi2sc_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_73/sim/bd_c31f_s00_ar_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_74/sim/bd_c31f_s00_r_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_75/sim/bd_c31f_s00_aw_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_76/sim/bd_c31f_s00_w_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_77/sim/bd_c31f_s00_b_node_1.sv" \

vlog -work smartconnect_v1_0 -64 -incr -mfcu  -sv -L axi_vip_v1_1_19 -L smartconnect_v1_0 -L zynq_ultra_ps_e_vip_v1_0_19 -L xilinx_vip "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/7f4f/hdl/sc_sc2axi_v1_0_vl_rfs.sv" \

vlog -work xil_defaultlib -64 -incr -mfcu  -sv -L axi_vip_v1_1_19 -L smartconnect_v1_0 -L zynq_ultra_ps_e_vip_v1_0_19 -L xilinx_vip "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_78/sim/bd_c31f_m00_sc2axi_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_79/sim/bd_c31f_m00_ar_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_80/sim/bd_c31f_m00_r_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_81/sim/bd_c31f_m00_aw_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_82/sim/bd_c31f_m00_w_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_83/sim/bd_c31f_m00_b_node_1.sv" \

vlog -work smartconnect_v1_0 -64 -incr -mfcu  -sv -L axi_vip_v1_1_19 -L smartconnect_v1_0 -L zynq_ultra_ps_e_vip_v1_0_19 -L xilinx_vip "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/37bc/hdl/sc_exit_v1_0_vl_rfs.sv" \

vlog -work xil_defaultlib -64 -incr -mfcu  -sv -L axi_vip_v1_1_19 -L smartconnect_v1_0 -L zynq_ultra_ps_e_vip_v1_0_19 -L xilinx_vip "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_84/sim/bd_c31f_m00_exit_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_85/sim/bd_c31f_m01_sc2axi_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_86/sim/bd_c31f_m01_ar_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_87/sim/bd_c31f_m01_r_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_88/sim/bd_c31f_m01_aw_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_89/sim/bd_c31f_m01_w_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_90/sim/bd_c31f_m01_b_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_91/sim/bd_c31f_m01_exit_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_92/sim/bd_c31f_m02_sc2axi_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_93/sim/bd_c31f_m02_ar_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_94/sim/bd_c31f_m02_r_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_95/sim/bd_c31f_m02_aw_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_96/sim/bd_c31f_m02_w_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_97/sim/bd_c31f_m02_b_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_98/sim/bd_c31f_m02_exit_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_99/sim/bd_c31f_m03_sc2axi_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_100/sim/bd_c31f_m03_ar_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_101/sim/bd_c31f_m03_r_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_102/sim/bd_c31f_m03_aw_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_103/sim/bd_c31f_m03_w_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_104/sim/bd_c31f_m03_b_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/ip/ip_105/sim/bd_c31f_m03_exit_1.sv" \

vlog -work xil_defaultlib -64 -incr -mfcu  "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/bd_0/sim/bd_c31f.v" \

vlog -work axi_register_slice_v2_1_33 -64 -incr -mfcu  "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/3ee4/hdl/axi_register_slice_v2_1_vl_rfs.v" \

vlog -work xil_defaultlib -64 -incr -mfcu  "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../bd/design_1/ip/design_1_phase1_axi_smc_3/sim/design_1_phase1_axi_smc_3.v" \

vcom -work xil_defaultlib -64 -93  \
"../../../bd/design_1/ip/design_1_phase1_rst_3/sim/design_1_phase1_rst_3.vhd" \

vcom -work axi_lite_ipif_v3_0_4 -64 -93  \
"../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/66ea/hdl/axi_lite_ipif_v3_0_vh_rfs.vhd" \

vcom -work interrupt_control_v3_1_5 -64 -93  \
"../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/d8cc/hdl/interrupt_control_v3_1_vh_rfs.vhd" \

vcom -work axi_gpio_v2_0_35 -64 -93  \
"../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6718/hdl/axi_gpio_v2_0_vh_rfs.vhd" \

vcom -work xil_defaultlib -64 -93  \
"../../../bd/design_1/ip/design_1_phase1_scratch_gpio_3/sim/design_1_phase1_scratch_gpio_3.vhd" \
"../../../bd/design_1/ip/design_1_phase1_version_gpio_3/sim/design_1_phase1_version_gpio_3.vhd" \

vlog -work xlslice_v1_0_4 -64 -incr -mfcu  "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/a97c/hdl/xlslice_v1_0_vl_rfs.v" \

vlog -work xil_defaultlib -64 -incr -mfcu  "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../bd/design_1/ip/design_1_phase1_irq_slice_3/sim/design_1_phase1_irq_slice_3.v" \
"../../../bd/design_1/ip/design_1_phase1_version_const_3/sim/design_1_phase1_version_const_3.v" \

vcom -work lib_pkg_v1_0_4 -64 -93  \
"../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/8c68/hdl/lib_pkg_v1_0_rfs.vhd" \

vlog -work fifo_generator_v13_2_11 -64 -incr -mfcu  "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6080/simulation/fifo_generator_vlog_beh.v" \

vcom -work fifo_generator_v13_2_11 -64 -93  \
"../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6080/hdl/fifo_generator_v13_2_rfs.vhd" \

vlog -work fifo_generator_v13_2_11 -64 -incr -mfcu  "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6080/hdl/fifo_generator_v13_2_rfs.v" \

vcom -work lib_fifo_v1_0_20 -64 -93  \
"../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/e160/hdl/lib_fifo_v1_0_rfs.vhd" \

vcom -work lib_srl_fifo_v1_0_4 -64 -93  \
"../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/1e5a/hdl/lib_srl_fifo_v1_0_rfs.vhd" \

vcom -work axi_datamover_v5_1_35 -64 -93  \
"../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/4277/hdl/axi_datamover_v5_1_vh_rfs.vhd" \

vcom -work axi_sg_v4_1_19 -64 -93  \
"../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/fc5d/hdl/axi_sg_v4_1_rfs.vhd" \

vcom -work axi_dma_v7_1_34 -64 -93  \
"../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/70ff/hdl/axi_dma_v7_1_vh_rfs.vhd" \

vcom -work xil_defaultlib -64 -93  \
"../../../bd/design_1/ip/design_1_phase2_axi_dma_0_1/sim/design_1_phase2_axi_dma_0.vhd" \

vlog -work xil_defaultlib -64 -incr -mfcu  "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../bd/design_1/ip/design_1_phase2_mem_smc_0_1/bd_0/ip/ip_0/sim/bd_d380_one_0.v" \

vcom -work xil_defaultlib -64 -93  \
"../../../bd/design_1/ip/design_1_phase2_mem_smc_0_1/bd_0/ip/ip_1/sim/bd_d380_psr_aclk_0.vhd" \

vlog -work xil_defaultlib -64 -incr -mfcu  -sv -L axi_vip_v1_1_19 -L smartconnect_v1_0 -L zynq_ultra_ps_e_vip_v1_0_19 -L xilinx_vip "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../bd/design_1/ip/design_1_phase2_mem_smc_0_1/bd_0/ip/ip_27/sim/bd_d380_ar_switchboard_1.sv" \
"../../../bd/design_1/ip/design_1_phase2_mem_smc_0_1/bd_0/ip/ip_28/sim/bd_d380_r_switchboard_1.sv" \
"../../../bd/design_1/ip/design_1_phase2_mem_smc_0_1/bd_0/ip/ip_29/sim/bd_d380_aw_switchboard_1.sv" \
"../../../bd/design_1/ip/design_1_phase2_mem_smc_0_1/bd_0/ip/ip_30/sim/bd_d380_w_switchboard_1.sv" \
"../../../bd/design_1/ip/design_1_phase2_mem_smc_0_1/bd_0/ip/ip_31/sim/bd_d380_b_switchboard_1.sv" \
"../../../bd/design_1/ip/design_1_phase2_mem_smc_0_1/bd_0/ip/ip_32/sim/bd_d380_s00_mmu_1.sv" \
"../../../bd/design_1/ip/design_1_phase2_mem_smc_0_1/bd_0/ip/ip_33/sim/bd_d380_s00_transaction_regulator_1.sv" \
"../../../bd/design_1/ip/design_1_phase2_mem_smc_0_1/bd_0/ip/ip_34/sim/bd_d380_s00_si_converter_1.sv" \
"../../../bd/design_1/ip/design_1_phase2_mem_smc_0_1/bd_0/ip/ip_35/sim/bd_d380_s00_axi2sc_1.sv" \
"../../../bd/design_1/ip/design_1_phase2_mem_smc_0_1/bd_0/ip/ip_36/sim/bd_d380_s00_ar_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase2_mem_smc_0_1/bd_0/ip/ip_37/sim/bd_d380_s00_r_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase2_mem_smc_0_1/bd_0/ip/ip_38/sim/bd_d380_s01_mmu_1.sv" \
"../../../bd/design_1/ip/design_1_phase2_mem_smc_0_1/bd_0/ip/ip_39/sim/bd_d380_s01_transaction_regulator_1.sv" \
"../../../bd/design_1/ip/design_1_phase2_mem_smc_0_1/bd_0/ip/ip_40/sim/bd_d380_s01_si_converter_1.sv" \
"../../../bd/design_1/ip/design_1_phase2_mem_smc_0_1/bd_0/ip/ip_41/sim/bd_d380_s01_axi2sc_1.sv" \
"../../../bd/design_1/ip/design_1_phase2_mem_smc_0_1/bd_0/ip/ip_42/sim/bd_d380_s01_aw_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase2_mem_smc_0_1/bd_0/ip/ip_43/sim/bd_d380_s01_w_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase2_mem_smc_0_1/bd_0/ip/ip_44/sim/bd_d380_s01_b_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase2_mem_smc_0_1/bd_0/ip/ip_45/sim/bd_d380_m00_sc2axi_1.sv" \
"../../../bd/design_1/ip/design_1_phase2_mem_smc_0_1/bd_0/ip/ip_46/sim/bd_d380_m00_ar_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase2_mem_smc_0_1/bd_0/ip/ip_47/sim/bd_d380_m00_r_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase2_mem_smc_0_1/bd_0/ip/ip_48/sim/bd_d380_m00_aw_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase2_mem_smc_0_1/bd_0/ip/ip_49/sim/bd_d380_m00_w_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase2_mem_smc_0_1/bd_0/ip/ip_50/sim/bd_d380_m00_b_node_1.sv" \
"../../../bd/design_1/ip/design_1_phase2_mem_smc_0_1/bd_0/ip/ip_51/sim/bd_d380_m00_exit_1.sv" \

vlog -work xil_defaultlib -64 -incr -mfcu  "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../bd/design_1/ip/design_1_phase2_mem_smc_0_1/bd_0/sim/bd_d380.v" \
"../../../bd/design_1/ip/design_1_phase2_mem_smc_0_1/sim/design_1_phase2_mem_smc_0.v" \

vlog -work xlconcat_v2_1_6 -64 -incr -mfcu  "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6120/hdl/xlconcat_v2_1_vl_rfs.v" \

vlog -work xil_defaultlib -64 -incr -mfcu  "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../bd/design_1/ip/design_1_phase2_irq_concat_0_1/sim/design_1_phase2_irq_concat_0.v" \

vcom -work xil_defaultlib -64 -93  \
"../../../bd/design_1/ip/design_1_phase2_reset_gpio_0/sim/design_1_phase2_reset_gpio_0.vhd" \

vlog -work xil_defaultlib -64 -incr -mfcu  "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/ec67/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/6f8f/hdl" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/f0b6/hdl/verilog" "+incdir+../../../../audio_dma.gen/sources_1/bd/design_1/ipshared/0127/hdl/verilog" "+incdir+/data/tools/Xilinx/Vivado/2024.2/data/xilinx_vip/include" \
"../../../bd/design_1/sim/design_1.v" \

vlog -work xil_defaultlib \
"glbl.v"

