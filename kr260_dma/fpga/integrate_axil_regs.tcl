set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_axil/kr260_axil.xpr
set_property ip_repo_paths {/data/fxlms/kr260_dma/fpga/ip_repo/kr260_axil_regs} [current_project]
update_ip_catalog
open_bd_design [get_files kria_axil_kit.bd]

# Remove the Stage A external-port M_AXI/M00_ACLK_0/M00_ARESETN_0 wiring
# in favor of a real BD-internal instance of the newly packaged
# kr260_axil_regs IP -- required so the device-tree generator has an
# actual BD peripheral with an address map to create a node for (a plain
# external-port RTL module, Stage A's original approach, is invisible to
# it entirely: DTG produced no pl.dtsi at all, "No PL ip's found").
delete_bd_objs [get_bd_intf_ports M_AXI]

create_bd_cell -type ip -vlnv user.org:user:kr260_axil_regs:1.0 kr260_axil_regs_0
connect_bd_intf_net [get_bd_intf_pins axi_interconnect_lpd/M00_AXI] [get_bd_intf_pins kr260_axil_regs_0/interface_aximm]
connect_bd_net [get_bd_ports M00_ACLK_0] [get_bd_pins kr260_axil_regs_0/ACLK]
connect_bd_net [get_bd_ports M00_ARESETN_0] [get_bd_pins kr260_axil_regs_0/ARESETN]

# Stage A: tie the FxLMS-specific inputs the same way kr260_axil_top.sv
# did as plain top-level RTL before -- no core attached yet.
create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 const_lo1
set_property -dict [list CONFIG.CONST_VAL {0} CONFIG.CONST_WIDTH {1}] [get_bd_cells const_lo1]
create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 const_hi1
set_property -dict [list CONFIG.CONST_VAL {1} CONFIG.CONST_WIDTH {1}] [get_bd_cells const_hi1]
create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 const_lo4
set_property -dict [list CONFIG.CONST_VAL {0} CONFIG.CONST_WIDTH {4}] [get_bd_cells const_lo4]
create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 const_lo24
set_property -dict [list CONFIG.CONST_VAL {0} CONFIG.CONST_WIDTH {24}] [get_bd_cells const_lo24]
create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 const_lo32
set_property -dict [list CONFIG.CONST_VAL {0} CONFIG.CONST_WIDTH {32}] [get_bd_cells const_lo32]

connect_bd_net [get_bd_pins const_lo1/dout] [get_bd_pins kr260_axil_regs_0/busy]
connect_bd_net [get_bd_pins const_hi1/dout] [get_bd_pins kr260_axil_regs_0/audio_clk_locked]
connect_bd_net [get_bd_pins const_lo1/dout] [get_bd_pins kr260_axil_regs_0/adc_fifo_overflow]
connect_bd_net [get_bd_pins const_lo1/dout] [get_bd_pins kr260_axil_regs_0/adc_fifo_underflow]
connect_bd_net [get_bd_pins const_lo1/dout] [get_bd_pins kr260_axil_regs_0/dac_fifo_overflow]
connect_bd_net [get_bd_pins const_lo1/dout] [get_bd_pins kr260_axil_regs_0/dac_fifo_underflow]
connect_bd_net [get_bd_pins const_lo4/dout] [get_bd_pins kr260_axil_regs_0/live_faults]
connect_bd_net [get_bd_pins const_lo24/dout] [get_bd_pins kr260_axil_regs_0/adc_peak_q23]
connect_bd_net [get_bd_pins const_lo24/dout] [get_bd_pins kr260_axil_regs_0/dac_peak_q23]
connect_bd_net [get_bd_pins const_lo32/dout] [get_bd_pins kr260_axil_regs_0/id_completed]
connect_bd_net [get_bd_pins const_lo32/dout] [get_bd_pins kr260_axil_regs_0/capture_drop_count]
connect_bd_net [get_bd_pins const_lo24/dout] [get_bd_pins kr260_axil_regs_0/shat_read_data]

assign_bd_address -offset 0x80000000 -range 0x1000 [get_bd_addr_segs {kr260_axil_regs_0/interface_aximm/reg0}]

validate_bd_design
save_bd_design
close_project
puts "INTEGRATE_AXIL_REGS_DONE"
