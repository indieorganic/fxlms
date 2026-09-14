open_project /data/fxlms/kr260_dma/fpga/kr260_fxlms/kr260_fxlms.xpr
if {[llength [get_files -quiet kr260_fxlms.xdc]] == 0} {
  add_files -fileset constrs_1 -norecurse /data/fxlms/kr260_dma/fpga/kr260_fxlms.xdc
}
close_project
puts "ADD_XDC_FXLMS_DONE"
