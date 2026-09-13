set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_dma/kr260_dma.xpr
open_bd_design [get_files kria_starter_kit.bd]

# 0xA000_0000 is the fixed 256M low aperture reachable ONLY through
# M_AXI_HPM0_FPD, and it collides with a pre-existing "fabric@a0000000"
# generic-uio placeholder already bound on the KR260 target board. The
# other fixed 256M low aperture, 0xB000_0000, is reachable only through
# M_AXI_HPM1_FPD (a separate PS master port), not through HPM0_FPD --
# confirmed the hard way (create_bd_addr_seg at 0xB0000000 via
# M_AXI_HPM0_FPD/Data errored: "Valid apertures are {<0xA000_0000
# [256M]>, ...}"). So reaching 0xB0000000 means moving axi_mcdma_0's
# S_AXI_LITE onto HPM1_FPD, not just re-assigning its address.

set ps [get_bd_cells zynq_ultra_ps_e_0]

puts "--- what's connected to ps8_0_axi_periph (the interconnect S_AXI_LITE currently goes through) ---"
puts [get_bd_intf_nets -of_objects [get_bd_intf_pins ps8_0_axi_periph/M00_AXI]]
foreach p [get_bd_intf_pins -of_objects [get_bd_cells ps8_0_axi_periph] -filter {MODE == Master}] {
  puts "$p -> [get_bd_intf_nets -of_objects $p -boundary_type lower]"
}

# Disconnect axi_mcdma_0/S_AXI_LITE from the existing HPM0_FPD path and
# remove its address segment; ps8_0_axi_periph exists solely to serve
# this one slave in this design, so remove it too once orphaned.
set old_seg [get_bd_addr_segs -quiet -of_objects [get_bd_intf_pins axi_mcdma_0/S_AXI_LITE]]
set range [get_property RANGE $old_seg]
if {$old_seg ne ""} { delete_bd_objs $old_seg }
delete_bd_objs [get_bd_intf_nets -of_objects [get_bd_intf_pins axi_mcdma_0/S_AXI_LITE]]
delete_bd_objs [get_bd_cells ps8_0_axi_periph]

set_property CONFIG.PSU__USE__M_AXI_GP1 {1} $ps

apply_bd_automation -rule xilinx.com:bd_rule:axi4 -config { Clk_master {Auto} Clk_slave {Auto} Clk_xbar {Auto} Master {/zynq_ultra_ps_e_0/M_AXI_HPM1_FPD} Slave {/axi_mcdma_0/S_AXI_LITE} ddr_seg {Auto} intc_ip {New AXI Interconnect} master_apm {0}} [get_bd_intf_pins axi_mcdma_0/S_AXI_LITE]

# apply_bd_automation auto-assigns 0xA000_0000 by default, which is
# invalid for HPM1_FPD (its own fixed aperture is 0xB000_0000); fix it
# up before validating.
set space [lindex [get_bd_addr_spaces -of_objects [get_bd_intf_pins zynq_ultra_ps_e_0/M_AXI_HPM1_FPD]] 0]
puts "space: $space range: $range"
set new_seg [get_bd_addr_segs -quiet /zynq_ultra_ps_e_0/Data/SEG_axi_mcdma_0_Reg]
if {$new_seg ne ""} { delete_bd_objs $new_seg }
create_bd_addr_seg -range $range -offset 0xB0000000 \
  $space \
  [get_bd_addr_segs axi_mcdma_0/S_AXI_LITE/Reg] \
  SEG_axi_mcdma_0_Reg

validate_bd_design
save_bd_design

puts "--- axi_mcdma_0/S_AXI_LITE segments after ---"
foreach s [get_bd_addr_segs -of_objects [get_bd_intf_pins axi_mcdma_0/S_AXI_LITE]] {
  puts "$s -> [get_property OFFSET $s] / [get_property RANGE $s]"
}

close_project
puts "MOVE_MCDMA_ADDR_DONE"
