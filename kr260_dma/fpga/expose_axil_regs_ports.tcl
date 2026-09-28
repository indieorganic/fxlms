set_param board.repoPaths [list /data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/board_files]
open_project /data/fxlms/kr260_dma/fpga/kr260_axil/kr260_axil.xpr
open_bd_design [get_files kria_axil_kit.bd]

# Stage B: the FxLMS core is now attached at the top level (plain RTL,
# same as kr260_fxlms_top.sv), so the register module's status inputs need
# to come from the real core/fault-monitor/peak-meter signals instead of
# Stage A's fixed test constants -- remove those xlconstant ties...
delete_bd_objs [get_bd_cells const_lo1] [get_bd_cells const_hi1] \
  [get_bd_cells const_lo4] [get_bd_cells const_lo24] [get_bd_cells const_lo32]

# ...and externalize every remaining kr260_axil_regs_0 pin (both the
# control outputs, previously left dangling with nothing to drive, and the
# status inputs just freed above) so kr260_axil_top.sv can wire them
# directly, the same way kr260_fxlms_top.sv wired
# kr260_fxlms_regs_bridge.sv's identical port list.
foreach p {
  dma_sw_reset audio_enable id_enable audio_ch_swap audio_ref_invert audio_err_invert
  output_gain_q23 output_mute output_gain_ramp_step limiter_threshold_q23
  ref_input_gain_q16 err_input_gain_q16
  watchdog_cycles heartbeat record_source_raw
  load_shat shat_load_addr shat_load_data shat_read_addr
  shat_read_data busy audio_clk_locked
  adc_fifo_overflow adc_fifo_underflow dac_fifo_overflow dac_fifo_underflow
  live_faults adc_peak_q23 dac_peak_q23 id_completed capture_drop_count
} {
  make_bd_pins_external -name $p [get_bd_pins kr260_axil_regs_0/$p]
}

validate_bd_design
save_bd_design
close_project
puts "EXPOSE_AXIL_REGS_PORTS_DONE"
