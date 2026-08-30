# Run the Phase-III replay correctness check (coefficient load + DMA replay
# compared bit-exactly against MATLAB) through Vivado's xsim MPSoC VIP model.
# First run scripts/add_phase3_replay_check_tb.tcl if the testbench is not in
# sim_1.

set script_dir [file dirname [file normalize [info script]]]
set project_dir [file normalize [file join $script_dir ..]]
open_project [file join $project_dir audio_dma.xpr]
set_property top tb_fpga_phase3_replay_check [get_filesets sim_1]
set_property top_auto_set 0 [get_filesets sim_1]
set_property -name {xsim.simulate.runtime} -value {all} -objects [get_filesets sim_1]
update_compile_order -fileset sim_1
launch_simulation -simset sim_1 -mode behavioral
close_project
