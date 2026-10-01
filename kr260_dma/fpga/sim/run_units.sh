#!/usr/bin/env bash
set -eo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "${XCELIUM_ENV:-$HOME/xc2403.env}" -64bit
set -u
out="$root/sim/results"
mkdir -p "$out"
cd "$out"

# i2s2_axis_engine: the earlier axi_mcdma-based design's TX engine. Kept and
# still tested even though kr260_top.sv no longer instantiates it (see
# fpga/audio_dma-ported redesign's header comments), in case it's reused
# again later.
xrun -64bit -sv -top tb_i2s2_axis_engine_48khz \
  "$root/tb/tb_i2s2_axis_engine_48khz.sv" \
  "$root/rtl/i2s2_axis_engine.sv" -l i2s2_48khz.log
rg -q '^PHASE5_I2S2_ENGINE_48KHZ_PASS' i2s2_48khz.log

# Current design's units: reused verbatim from fpga/audio_dma (playback
# stream + DAC CDC upsample) plus the two new modules this port added
# (record stream, minimal control register bank).
xrun -64bit -sv -top tb_i2s_playback_stream \
  "$root/tb/tb_i2s_playback_stream.sv" \
  "$root/rtl/i2s_playback_stream.sv" "$root/rtl/audio_cdc_fifo.sv" -l playback_stream.log
rg -q '^PHASE5_PLAYBACK_STREAM_PASS' playback_stream.log

xrun -64bit -sv -top tb_audio_dac_cdc_upsample \
  "$root/tb/tb_audio_dac_cdc_upsample.sv" \
  "$root/rtl/audio_dac_cdc_upsample.sv" "$root/rtl/audio_cdc_fifo.sv" -l dac_cdc_upsample.log
rg -q '^PHASE5_DAC_CDC_UPSAMPLE_PASS' dac_cdc_upsample.log

xrun -64bit -sv -top tb_i2s_record_stream \
  "$root/tb/tb_i2s_record_stream.sv" \
  "$root/rtl/i2s_record_stream.sv" "$root/rtl/audio_cdc_fifo.sv" -l record_stream.log
rg -q '^I2S_RECORD_STREAM_PASS' record_stream.log

xrun -64bit -sv -top tb_i2s_record_packets \
  "$root/tb/tb_i2s_record_packets.sv" \
  "$root/rtl/i2s_record_stream.sv" "$root/rtl/audio_cdc_fifo.sv" -l record_packets.log
rg -q '^I2S_RECORD_PACKETS_PASS' record_packets.log

xrun -64bit -sv -top tb_kr260_axil_regs \
  "$root/tb/tb_kr260_axil_regs.sv" "$root/rtl/kr260_axil_regs.sv" -l axil_regs.log
rg -q '^KR260_AXIL_REGS_PASS' axil_regs.log

xrun -64bit -sv -top tb_kr260_audio_ctrl_regs \
  "$root/tb/tb_kr260_audio_ctrl_regs.sv" \
  "$root/rtl/kr260_audio_ctrl_regs.sv" -l ctrl_regs.log
rg -q '^KR260_AUDIO_CTRL_REGS_PASS' ctrl_regs.log

echo "PASS"
