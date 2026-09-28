set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_axil_dma/kr260_axil_dma.xpr
update_ip_catalog -rebuild
open_bd_design [get_files kria_axil_kit.bd]
set stale [get_ips -all -filter {IPDEF =~ "user.org:user:kr260_axil_regs:*"}]
if {[llength $stale] != 0} { upgrade_ip $stale }
foreach p {ref_input_gain_q16 err_input_gain_q16} {
  if {[llength [get_bd_ports -quiet $p]] == 0} {
    make_bd_pins_external -name $p [get_bd_pins kr260_axil_regs_0/$p]
  }
}
validate_bd_design
save_bd_design
generate_target all [get_files kria_axil_kit.bd]
close_project
puts "ADD_INPUT_GAIN_PORTS_AXIL_DMA_DONE"
