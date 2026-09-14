set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_axil/kr260_axil.xpr
update_ip_catalog -rebuild
open_bd_design [get_files kria_axil_kit.bd]

set stale [get_ips -all -filter {IPDEF =~ "user.org:user:kr260_axil_regs:*"}]
upgrade_ip $stale

foreach p {
  mode dplant_coef_load dplant_coef_load_addr dplant_coef_load_data
  p4_x_in p4_d_in p4_sample_commit p4_y_out p4_e_out p4_result_count core_idle
} {
  make_bd_pins_external -name $p [get_bd_pins kr260_axil_regs_0/$p]
}

validate_bd_design
save_bd_design
close_project
puts "ADD_PHASE4_PORTS_DONE"
