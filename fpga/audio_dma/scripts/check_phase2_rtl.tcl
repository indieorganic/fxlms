# Elaborate the complete Phase-II top without running synthesis or place/route.
set script_dir   [file dirname [file normalize [info script]]]
set project_dir  [file normalize [file join $script_dir ..]]
open_project [file join $project_dir audio_dma.xpr]
update_compile_order -fileset sources_1
reset_run synth_1
launch_runs synth_1 -jobs 4
wait_on_run synth_1
set run_status [get_property STATUS [get_runs synth_1]]
if {$run_status ne "synth_design Complete!"} {
  error "Phase-II synthesis failed: $run_status"
}
puts "PHASE2_RTL_CHECK: COMPLETE"
close_project
