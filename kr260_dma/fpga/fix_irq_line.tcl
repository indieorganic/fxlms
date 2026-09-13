set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_dma/kr260_dma.xpr
open_bd_design [get_files kria_starter_kit.bd]

# GIC SPI 89 (pl_ps_irq0 bit 0, xlconcat_irq/In0 -> mm2s_ch1_introut) is
# already claimed at boot on the KR260 target board by a static
# "fabric@A0000000" generic-uio placeholder in its base device tree,
# independent of this design's own IP addresses (confirmed: moving
# axi_mcdma_0 to 0xB0000000 didn't change which physical interrupt wire
# it uses -- xilinx-vdma still failed requesting "IRQ 64"/SPI89 against
# "fabric"). Only SPI89 is reserved this way (checked every
# /proc/device-tree/axi/*fabric* node on the board), so shift our 3
# real interrupts up by one slot: tie xlconcat_irq/In0 to a constant 0
# (landing it on the already-occupied SPI89, unused) and move
# mm2s_ch1/mm2s_ch2/s2mm_ch1 to In1/In2/In3 (SPI90/91/92).

delete_bd_objs [get_bd_nets -of_objects [get_bd_pins axi_mcdma_0/mm2s_ch1_introut]]
delete_bd_objs [get_bd_nets -of_objects [get_bd_pins axi_mcdma_0/mm2s_ch2_introut]]
delete_bd_objs [get_bd_nets -of_objects [get_bd_pins axi_mcdma_0/s2mm_ch1_introut]]

set_property CONFIG.NUM_PORTS {4} [get_bd_cells xlconcat_irq]

create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 xlconstant_irq0
set_property -dict [list CONFIG.CONST_WIDTH {1} CONFIG.CONST_VAL {0}] [get_bd_cells xlconstant_irq0]

connect_bd_net [get_bd_pins xlconstant_irq0/dout] [get_bd_pins xlconcat_irq/In0]
connect_bd_net [get_bd_pins axi_mcdma_0/mm2s_ch1_introut] [get_bd_pins xlconcat_irq/In1]
connect_bd_net [get_bd_pins axi_mcdma_0/mm2s_ch2_introut] [get_bd_pins xlconcat_irq/In2]
connect_bd_net [get_bd_pins axi_mcdma_0/s2mm_ch1_introut] [get_bd_pins xlconcat_irq/In3]

validate_bd_design
save_bd_design
close_project

open_project /data/fxlms/kr260_dma/fpga/kr260_dma/kr260_dma.xpr
reset_run synth_1
launch_runs synth_1 -jobs 12
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] != "100%"} {
  puts "SYNTH_FAILED"
  close_project
  exit 1
}
puts "SYNTH_OK"

reset_run impl_1
launch_runs impl_1 -to_step write_bitstream -jobs 12
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] != "100%"} {
  puts "IMPL_FAILED"
  close_project
  exit 1
}
puts "IMPL_OK"

open_run impl_1
write_hw_platform -fixed -include_bit -force /data/fxlms/kr260_dma/fpga/kr260_top.xsa
close_project
puts "FIX_IRQ_LINE_DONE"
