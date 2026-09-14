open_project /data/fxlms/kr260_dma/fpga/kr260_fxlms/kr260_fxlms.xpr
set run [get_runs synth_1]
foreach prop {FLATTEN_HIERARCHY STRATEGY {STEPS.SYNTH_DESIGN.ARGS.FLATTEN_HIERARCHY} {STEPS.SYNTH_DESIGN.ARGS.RESOURCE_SHARING} {STEPS.SYNTH_DESIGN.ARGS.MORE OPTIONS}} {
  if {[catch {puts "$prop = [get_property $prop $run]"} err]} { puts "$prop : n/a ($err)" }
}
close_project
