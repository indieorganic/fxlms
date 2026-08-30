set script_dir [file dirname [file normalize [info script]]]
set project_dir [file normalize [file join $script_dir ..]]
open_project [file join $project_dir audio_dma.xpr]
set rtl_file [file normalize [file join $project_dir .. .. rtl fxlms_replay_stream.sv]]
if {[get_files -quiet $rtl_file] eq ""} { add_files -fileset sources_1 -norecurse $rtl_file }
set_property used_in_synthesis true [get_files $rtl_file]
set_property used_in_implementation true [get_files $rtl_file]
set_property used_in_simulation true [get_files $rtl_file]
update_compile_order -fileset sources_1
close_project
