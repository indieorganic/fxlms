# Add the MPSoC VIP DMA smoke test to the existing Vivado simulation set.
# Run from any directory with:
#   vivado -mode batch -source scripts/add_mpsoc_vip_tb.tcl

set script_dir [file dirname [file normalize [info script]]]
set project_dir [file normalize [file join $script_dir ..]]
set project_xpr [file join $project_dir audio_dma.xpr]
set tb_file     [file join $project_dir tb tb_fpga_mpsoc_vip.sv]

open_project $project_xpr
if {[get_files -quiet $tb_file] eq ""} {
  add_files -fileset sim_1 -norecurse $tb_file
}
set_property file_type SystemVerilog [get_files $tb_file]
set_property used_in_synthesis false [get_files $tb_file]
set_property used_in_implementation false [get_files $tb_file]
set_property top tb_fpga_mpsoc_vip [get_filesets sim_1]
set_property top_auto_set 0 [get_filesets sim_1]
update_compile_order -fileset sim_1
close_project
