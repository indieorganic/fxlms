open_project /data/fxlms/kr260_dma/fpga/kr260_fxlms/kr260_fxlms.xpr
open_bd_design [get_files kria_fxlms_kit.bd]
foreach seg [get_bd_addr_segs -of_objects [get_bd_addr_spaces /zynq_ultra_ps_e_0/Data]] {
  puts "SEG: $seg  offset=[get_property OFFSET $seg]  range=[get_property RANGE $seg]"
}
puts "PORTS:"
foreach p [get_bd_ports] { puts "  [get_property NAME $p] : [get_property DIR $p] [get_property LEFT $p]:[get_property RIGHT $p]" }
close_project
