# Isolated OOC implementation check; never modifies a deployed board project.
set fpga [file dirname [file dirname [file normalize [info script]]]]
set repo [file dirname [file dirname $fpga]]
set out [file join $repo lab results 2026-11-12_reference_only_fir synthesis]
if {[llength $argv]} {set out [file normalize [lindex $argv 0]]}
file mkdir $out
cd $out
set_param general.maxThreads 4
read_verilog -sv [list $fpga/rtl/reference_only_fir_core.sv $fpga/rtl/reference_only_anc_stream.sv]
synth_design -mode out_of_context -top reference_only_anc_stream -part xck26-sfvc784-2LV-c -generic TAPS=256
create_clock -name clk -period 10.000 [get_ports clk]
set_property HD.CLK_SRC BUFGCE_X0Y0 [get_ports clk]
set_input_delay 2.0 -clock clk [get_ports -filter {DIRECTION == IN && NAME != clk}]
set_output_delay 2.0 -clock clk [get_ports -filter {DIRECTION == OUT}]
report_utilization -file $out/utilization_synth.rpt
opt_design
place_design
phys_opt_design
route_design
phys_opt_design -hold_fix
route_design
report_utilization -file $out/utilization_route.rpt
report_timing_summary -delay_type min_max -report_unconstrained -file $out/timing.rpt
report_drc -file $out/drc.rpt
write_checkpoint -force $out/reference_only_routed.dcp
set setup [get_property SLACK [get_timing_paths -delay_type max -max_paths 1]]
set hold [get_property SLACK [get_timing_paths -delay_type min -max_paths 1]]
set f [open $out/result.json w]
puts $f "{\"top\":\"reference_only_anc_stream\",\"taps\":256,\"clock_mhz\":100,\"setup_slack_ns\":$setup,\"hold_slack_ns\":$hold,\"scope\":\"isolated out-of-context implementation, not board integration\"}"
close $f
if {$setup < 0 || $hold < 0} {error "Reference-only OOC timing failed"}
puts "REFERENCE_ONLY_OOC_PASS setup=$setup hold=$hold"
