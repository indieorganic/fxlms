open_project /data/fxlms/kr260_dma/fpga/kr260_fxlms/kr260_fxlms.xpr
set_property AUTO_INCREMENTAL_CHECKPOINT 0 [get_runs synth_1]
set_property INCREMENTAL_CHECKPOINT {} [get_runs synth_1]
puts "AUTO_INCREMENTAL_CHECKPOINT now = [get_property AUTO_INCREMENTAL_CHECKPOINT [get_runs synth_1]]"
puts "INCREMENTAL_CHECKPOINT now = [get_property INCREMENTAL_CHECKPOINT [get_runs synth_1]]"
close_project
puts "DISABLE_INCR_SYNTH_DONE"
