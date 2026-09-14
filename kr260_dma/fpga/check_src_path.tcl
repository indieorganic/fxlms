open_project /data/fxlms/kr260_dma/fpga/kr260_fxlms/kr260_fxlms.xpr
set f [get_files -all *anc_fxlms_24k_bram.sv]
foreach ff $f { puts "FILE: $ff" }
close_project
