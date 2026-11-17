# Build ANC3: FxLMS, anc-engine and reference-only, with WAV and replay support.
set root [file dirname [file normalize [info script]]]
if {[llength $argv]} { set root [file normalize [lindex $argv 0]] }
set objective 0
if {[llength $argv] > 1} { set objective [lindex $argv 1] }
if {$objective ni {0 1 2}} { error "Objective must be 0, 1 or 2" }
# Use the installed board store rather than the original developer's path.
set board_repo [file join $::env(XILINX_VIVADO) data xhub boards XilinxBoardStore boards Xilinx]
set_param board.repoPaths [list $board_repo]
open_project $root/kr260_anc3/kr260_anc3.xpr
set_property top kr260_anc3_top [get_filesets sources_1]
add_files -norecurse [list $root/rtl/anc_trace_record_stream.sv $root/rtl/anc_replay_telemetry.sv $root/rtl/reference_only_fir_core.sv $root/rtl/reference_only_board_core.sv]
set_property generic ENGINE_UPDATE_OBJECTIVE=$objective [get_filesets sources_1]
puts "ENGINE_UPDATE_OBJECTIVE=$objective"
set_property ip_repo_paths [list $root/ip_repo/kr260_axil_regs] [current_project]
set_property board_part xilinx.com:kr260_som:part0:1.1 [current_project]
set_property board_connections {som240_1_connector xilinx.com:kr260_carrier:som240_1_connector:1.1 som240_2_connector xilinx.com:kr260_carrier:som240_2_connector:1.1} [current_project]
update_ip_catalog -rebuild
open_bd_design [get_files kria_axil_kit.bd]
report_ip_status -file $root/ip_status_before.rpt
upgrade_bd_cells [get_bd_cells -filter {TYPE == ip}]
# ANC3: live modes 2, 6 and 7; mode 5 reserved and muted.
set_property CONFIG.VERSION_VALUE 0x414e4333 [get_bd_cells kr260_axil_regs_0]
report_ip_status -file $root/ip_status_after.rpt
if {![llength [get_bd_ports -quiet wav_record_frames]]} {
    make_bd_pins_external -name wav_record_frames [get_bd_pins kr260_axil_regs_0/wav_record_frames]
}
validate_bd_design
save_bd_design
generate_target all [get_files kria_axil_kit.bd]
set_property AUTO_INCREMENTAL_CHECKPOINT 0 [get_runs synth_1]
set_property INCREMENTAL_CHECKPOINT {} [get_runs synth_1]
set_property STEPS.WRITE_BITSTREAM.ARGS.BIN_FILE true [get_runs impl_1]
update_compile_order -fileset sources_1
# Keep completed IP checkpoints; reset interrupted/failed dependencies.
foreach run [get_runs *synth_1] {
    if {[get_property PROGRESS $run] ne "100%"} { reset_run $run }
}
reset_run synth_1
launch_runs synth_1 -jobs 2
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] ne "100%"} { error "SYNTH_FAILED" }
puts "SYNTH_OK"
open_run synth_1
set aurras [get_cells -hier -quiet -filter {REF_NAME =~ *aurras* || ORIG_REF_NAME =~ *aurras*}]
if {[llength $aurras]} {error "Unexpected removed ANC core: $aurras"}
set cores [dict create]
foreach core {anc_fxlms_24k_bram anc_engine_core reference_only_fir_core} {
    set cells [get_cells -hier -quiet -filter "REF_NAME == $core || ORIG_REF_NAME == $core"]
    if {[llength $cells] != 1} {error "Expected exactly one $core, found $cells"}
    dict set cores $core $cells
}
set fd [open $root/kr260_anc3/core_inventory.txt w];puts $fd $cores;close $fd
report_utilization -hierarchical -file $root/kr260_anc3/synthesis_utilization.rpt
close_design
launch_runs impl_1 -to_step write_bitstream -jobs 2
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} { error "IMPL_FAILED" }
open_run impl_1
report_timing_summary -file $root/kr260_anc3/timing_summary.rpt
foreach delay {min max} {
    set paths [get_timing_paths -delay_type $delay -max_paths 1]
    if {![llength $paths] || [get_property SLACK $paths] < 0} { error "TIMING_FAILED ($delay)" }
}
set image_name kr260_anc3
if {$objective != 0} { append image_name _obj$objective }
write_hw_platform -fixed -include_bit -force $root/${image_name}_top.xsa
report_utilization -hierarchical -file $root/kr260_anc3/implementation_utilization.rpt
puts "BUILD_ANC3_DONE"
close_project
