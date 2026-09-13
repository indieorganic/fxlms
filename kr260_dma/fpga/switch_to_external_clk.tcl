set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_dma/kr260_dma.xpr
open_bd_design [get_files kria_starter_kit.bd]

set ps [get_bd_cells zynq_ultra_ps_e_0]

# Revert PL1: the I2S/mclk domain now comes from a fabric MMCM fed by the
# board's own 25MHz oscillator (pin C3), matching how the sibling KR260
# project at /data/xgspon/olt-2-onu-sim/ (clock.xdc/pinout.xdc: PACKAGE_PIN
# C3, IOSTANDARD LVCMOS18, feeding a clk_wiz MMCM) does exactly this --
# not a second PS-generated clock, whose discrete divider granularity
# couldn't reach 24.576MHz precisely (best achievable was 24.39MHz, ~0.76%
# off 48kHz; a fabric MMCM from 25MHz reaches 24.575848MHz, ~0.0002% off).
set_property CONFIG.PSU__FPGA_PL1_ENABLE {0} $ps

# Remove the now-unused mclk port (was pl_clk1 passthrough) and
# proc_sys_reset_mclk (its whole purpose was synchronizing a reset for
# that domain, which no longer exists inside the BD -- the mclk domain
# now lives entirely in kr260_top.sv, fed by an external-clock MMCM, with
# its own reset synchronizer there instead, matching this project's other
# CDC domains).
delete_bd_objs [get_bd_nets -of_objects [get_bd_ports mclk]]
delete_bd_objs [get_bd_ports mclk]
delete_bd_objs [get_bd_ports peripheral_aresetn_mclk]
delete_bd_objs [get_bd_cells proc_sys_reset_mclk]

validate_bd_design
save_bd_design
close_project
puts "SWITCH_TO_EXTERNAL_CLK_DONE"
