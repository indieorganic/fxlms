open_project /data/fxlms/kr260_dma/fpga/kr260_fxlms/kr260_fxlms.xpr
set run [get_runs synth_1]
foreach prop {AUTO_INCREMENTAL_CHECKPOINT INCREMENTAL_CHECKPOINT} {
  if {[catch {puts "$prop = [get_property $prop $run]"} err]} { puts "$prop : n/a" }
}
close_project
