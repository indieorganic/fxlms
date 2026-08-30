set d [file normalize [file join [file dirname [file normalize [info script]]] ..]]
open_project [file join $d audio_dma.xpr]
set f [file normalize [file join $d tb tb_fpga_phase3_replay_check.sv]]
if {[get_files -quiet $f] eq ""} { add_files -fileset sim_1 -norecurse $f }
set_property file_type SystemVerilog [get_files $f]
set_property used_in_synthesis false [get_files $f]
set_property used_in_implementation false [get_files $f]
set_property top tb_fpga_phase3_replay_check [get_filesets sim_1]
set_property top_auto_set 0 [get_filesets sim_1]
update_compile_order -fileset sim_1
close_project
