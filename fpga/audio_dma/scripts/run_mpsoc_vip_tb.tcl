# Run the MPSoC VIP register/DMA test through Vivado's Xcelium integration.
# First run scripts/add_mpsoc_vip_tb.tcl if the testbench is not in sim_1.

set script_dir [file dirname [file normalize [info script]]]
set project_dir [file normalize [file join $script_dir ..]]
open_project [file join $project_dir audio_dma.xpr]
set_property target_simulator Xcelium [current_project]
set_property top tb_fpga_mpsoc_vip [get_filesets sim_1]
set_property top_auto_set 0 [get_filesets sim_1]
update_compile_order -fileset sim_1
launch_simulation -simset sim_1 -mode behavioral
close_project
