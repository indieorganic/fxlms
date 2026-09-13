#!/usr/bin/env bash
set -eo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "${XCELIUM_ENV:-$HOME/xc2403.env}" -64bit
set -u
out="$root/sim/phase5_results/units"
mkdir -p "$out"
cd "$out"
xrun -64bit -sv -top tb_phase5_units "$root/tb/phase5/tb_phase5_units.sv" \
  "$root/rtl/audio_cdc_fifo.sv" "$root/rtl/audio_output_stage.sv" \
  "$root/rtl/audio_fault_monitor.sv" -l units.log
rg -q PHASE5_UNITS_PASS units.log
xrun -64bit -sv -top tb_phase5_regs "$root/tb/phase5/tb_phase5_regs.sv" \
  "$root/rtl/axi_control_regs.sv" -l regs.log
rg -q PHASE5_REGS_PASS regs.log
xrun -64bit -sv -top tb_phase5_top "$root/tb/phase5/phase5_ps_clock_bfm.sv" \
  "$root/tb/phase5/tb_phase5_top.sv" \
  "$root/rtl/fpga_top.sv" "$root/rtl/audio_mmcm.sv" "$root/rtl/audio_clk_gen.sv" \
  "$root/rtl/i2s_rx.sv" "$root/rtl/i2s_tx.sv" "$root/rtl/audio_cdc_fifo.sv" \
  "$root/rtl/audio_dac_cdc_upsample.sv" \
  "$root/rtl/i2s2_axis_engine.sv" "$root/rtl/axis_volume_controller.sv" \
  "$root/rtl/audio_output_stage.sv" "$root/rtl/audio_fault_monitor.sv" "$root/rtl/peak_meter.sv" \
  "$root/rtl/axi_control_regs.sv" "$root/rtl/dma_reset_ctrl.sv" \
  "$root/rtl/fxlms_live_stream.sv" "$root/rtl/i2s_playback_stream.sv" "$root/rtl/fxlms_core_arbiter.sv" \
  "$root/rtl/fxlms_replay_stream.sv" "$root/rtl/fxlms_closed_loop_stream.sv" \
  "$root/rtl/secondary_path_fir.sv" "$root/rtl/anc_fxlms_24k_bram.sv" \
  "$root/rtl/nlms_gain_div_q23.sv" "$root/rtl/udiv64_seq.sv" -l top.log
rg -q PHASE5_TOP_PASS top.log
xrun -64bit -sv -top tb_phase5_compat "$root/tb/phase5/tb_phase5_compat.sv" \
  "$root/rtl/fxlms_replay_stream.sv" "$root/rtl/fxlms_closed_loop_stream.sv" \
  "$root/rtl/fxlms_core_arbiter.sv" "$root/rtl/secondary_path_fir.sv" \
  "$root/rtl/anc_fxlms_24k_bram.sv" "$root/rtl/nlms_gain_div_q23.sv" \
  "$root/rtl/udiv64_seq.sv" +legacy_vectors="$root/matlab/matlab_out_bittrue_fixed_v2_24k" \
  +samples="${PHASE5_COMPAT_SAMPLES:-512}" -l compat.log
rg -q '^PHASE5_COMPAT_PASS phase=3' compat.log
rg -q '^PHASE5_COMPAT_PASS phase=4' compat.log
xrun -64bit -sv -top tb_phase5_i2s "$root/tb/phase5/tb_phase5_i2s.sv" \
  "$root/rtl/audio_clk_gen.sv" "$root/rtl/i2s_rx.sv" "$root/rtl/i2s_tx.sv" -l i2s.log
rg -q '^PHASE5_I2S_PASS' i2s.log
xrun -64bit -sv -top tb_i2s_playback_stream "$root/tb/phase5/tb_i2s_playback_stream.sv" \
  "$root/rtl/i2s_playback_stream.sv" "$root/rtl/audio_cdc_fifo.sv" -l playback_stream.log
rg -q '^PHASE5_PLAYBACK_STREAM_PASS' playback_stream.log
xrun -64bit -sv -top tb_audio_dac_cdc_upsample "$root/tb/phase5/tb_audio_dac_cdc_upsample.sv" \
  "$root/rtl/audio_dac_cdc_upsample.sv" "$root/rtl/audio_cdc_fifo.sv" -l dac_cdc_upsample.log
rg -q '^PHASE5_DAC_CDC_UPSAMPLE_PASS' dac_cdc_upsample.log
xrun -64bit -sv -top tb_i2s2_loopback_engine "$root/tb/phase5/tb_i2s2_loopback_engine.sv" \
  "$root/rtl/i2s2_axis_engine.sv" "$root/rtl/axis_volume_controller.sv" -l i2s2_loopback_engine.log
rg -q '^PHASE5_I2S2_LOOPBACK_ENGINE_PASS' i2s2_loopback_engine.log
