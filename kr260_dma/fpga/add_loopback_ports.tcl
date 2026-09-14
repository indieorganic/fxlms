set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_axil/kr260_axil.xpr
update_ip_catalog -rebuild
open_bd_design [get_files kria_axil_kit.bd]

# kr260_axil_regs.sv gained two new ports (loopback_enable,
# loopback_error_select) at the same VLNV -- refresh the existing BD cell
# against the updated packaged component.
set stale [get_ips -all -filter {IPDEF =~ "user.org:user:kr260_axil_regs:*"}]
upgrade_ip $stale

make_bd_pins_external -name loopback_enable [get_bd_pins kr260_axil_regs_0/loopback_enable]
make_bd_pins_external -name loopback_error_select [get_bd_pins kr260_axil_regs_0/loopback_error_select]

validate_bd_design
save_bd_design
close_project
puts "ADD_LOOPBACK_PORTS_DONE"
