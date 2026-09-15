set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_axil_dma/kr260_axil_dma.xpr
update_ip_catalog -rebuild
open_bd_design [get_files kria_axil_kit.bd]

set stale [get_ips -all -filter {IPDEF =~ "user.org:user:kr260_axil_regs:*"}]
upgrade_ip $stale

# mode already exists as an external port (inherited from the cloned
# kr260_axil project, 2 bits wide); upgrade_ip above widens the IP's own
# mode pin to 3 bits (see kr260_axil_regs.sv), but leaves the old 2-bit
# external port's net in a state make_bd_pins_external silently refuses to
# re-externalize (no error, just no new port -- confirmed by deleting only
# the port object first, which left the pin's net "/kr260_axil_regs_0_mode"
# behind and made every later attempt fail the same silent way). Deleting
# the NET itself, not just the port, clears whatever stale state causes
# this -- confirmed working.
set mode_net [get_bd_nets -quiet -of_objects [get_bd_pins kr260_axil_regs_0/mode]]
if {[llength $mode_net] != 0} { delete_bd_objs $mode_net }
make_bd_pins_external -name mode [get_bd_pins kr260_axil_regs_0/mode]

foreach p {
  wav_replay_enable wav_record_enable wav_fabric_reset
  playback_fifo_overflow playback_fifo_underflow
  record_fifo_overflow record_fifo_underflow
} {
  make_bd_pins_external -name $p [get_bd_pins kr260_axil_regs_0/$p]
}

validate_bd_design
save_bd_design

# create_axil_dma_project.tcl's generate_target/make_wrapper only ran once,
# before this script's BD edits -- the wrapper/synth Verilog output
# products are otherwise stale and won't reflect the new mode width or WAV
# ports at all (confirmed: synth failed with "named port connection 'mode'
# does not exist" until this was added). Regenerate now that the BD is
# final.
generate_target all [get_files kria_axil_kit.bd]

close_project
puts "ADD_WAV_PORTS_AXIL_DMA_DONE"
