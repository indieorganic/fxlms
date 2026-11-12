#!/usr/bin/env bash
set -eo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "${XCELIUM_ENV:-$HOME/xc2403.env}" -64bit
set -u
out="$root/sim/results"
mkdir -p "$out"
cd "$out"

# Reference-only fixed FIR: independent integer arithmetic and protection tests.
/usr/bin/python3 "$root/sim/generate_reference_only_tests.py" "$out/reference_only" --unit-only
xrun -64bit -sv -top tb_reference_only_fir \
  "$root/rtl/reference_only_fir_core.sv" "$root/tb/tb_reference_only_fir.sv" \
  +vectors="$out/reference_only/unit_vectors.txt" -l reference_only_units.log
rg -q '^REFERENCE_ONLY_UNITS_PASS' reference_only_units.log

# Diagnostic recorder ABI, finite acquisition and passive replay telemetry CDC.
xrun -64bit -sv -top tb_three_signal_capture \
  "$root/tb/tb_three_signal_capture.sv" "$root/rtl/anc_trace_record_stream.sv" \
  "$root/rtl/anc_replay_telemetry.sv" "$root/rtl/audio_cdc_fifo.sv" -l three_signal_capture.log
rg -q '^THREE_SIGNAL_CAPTURE_PASS' three_signal_capture.log

python3 "$root/sim/anc_engine/run_reference.py" --q24 --generate-only
xrun -64bit -sv -top tb_anc_engine_core +define+ENGINE_Q=24 +define+ENGINE_LEGACY=0 \
  "$root/tb/tb_anc_engine_core.sv" "$root/rtl/anc_engine_core.sv" \
  +vectors="$out/engine_q24/vectors.txt" -l anc_engine_q24.log
rg -q '^ANC_ENGINE_BITEXACT_PASS' anc_engine_q24.log
for test in guard precision; do
  xrun -64bit -sv -top "tb_anc_engine_$test" \
    "$root/tb/tb_anc_engine_$test.sv" "$root/rtl/anc_engine_core.sv" "$root/rtl/audio_output_stage.sv" -l "anc_engine_$test.log"
  rg -q 'ANC_ENGINE_.*_PASS' "anc_engine_$test.log"
done

python3 "$root/sim/anc_engine/run_reference.py" --small --generate-only
xrun -64bit -sv -top tb_anc_engine_core +define+ENGINE_TAPS=32 +define+ENGINE_SHAT=16 +define+ENGINE_FS=16000 \
  "$root/tb/tb_anc_engine_core.sv" "$root/rtl/anc_engine_core.sv" \
  +vectors="$out/engine_small/vectors.txt" -l anc_engine_reference.log
rg -q '^ANC_ENGINE_BITEXACT_PASS' anc_engine_reference.log

python3 "$root/sim/anc_engine/run_reference.py" --generate-only
xrun -64bit -sv -top tb_anc_engine_live \
  "$root/tb/tb_anc_engine_live.sv" "$root/rtl/anc_engine_core.sv" \
  "$root/rtl/fxlms_live_stream.sv" "$root/rtl/audio_cdc_fifo.sv" \
  +vectors="$out/engine_kr260/vectors.txt" -l anc_engine_live.log
rg -q '^ANC_ENGINE_LIVE_PASS' anc_engine_live.log

xrun -64bit -sv -top tb_aurras_fixed_fir_core \
  "$root/tb/tb_aurras_fixed_fir_core.sv" \
  "$root/rtl/aurras_fixed_fir_core.sv" "$root/rtl/audio_output_stage.sv" -l aurras_fixed_fir.log
rg -q '^AURRAS_FIXED_FIR_PASS' aurras_fixed_fir.log

xrun -64bit -sv -top tb_aurras_deadline \
  "$root/tb/tb_aurras_deadline.sv" \
  "$root/rtl/aurras_fixed_fir_core.sv" -l aurras_deadline.log
rg -q '^AURRAS_DEADLINE_PASS' aurras_deadline.log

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

# An asynchronous software mode write must not strand an in-flight ANC sample.
xrun -64bit -sv -top tb_live_mode_drain \
  "$root/tb/tb_live_mode_drain.sv" "$root/rtl/fxlms_core_arbiter.sv" \
  "$root/rtl/anc_fxlms_24k_bram.sv" "$root/rtl/nlms_gain_div_q23.sv" \
  "$root/rtl/udiv64_seq.sv" "$root/rtl/audio_fault_monitor.sv" -l live_mode_drain.log
rg -q '^LIVE_MODE_DRAIN_PASS' live_mode_drain.log

# Preserve loaded SHAT across live startup; compares 2000 outputs bit-for-bit.
xrun -64bit -sv -top tb_live_shat_persistence \
  "$root/tb/tb_live_shat_persistence.sv" "$root/rtl/fxlms_live_stream.sv" \
  "$root/rtl/fxlms_core_arbiter.sv" "$root/rtl/anc_fxlms_24k_bram.sv" \
  "$root/rtl/nlms_gain_div_q23.sv" "$root/rtl/udiv64_seq.sv" \
  "$root/rtl/audio_cdc_fifo.sv" "$root/rtl/audio_output_stage.sv" "$root/rtl/peak_meter.sv" \
  +vectors="$root/../../matlab/matlab_out_bittrue_fixed_v2_24k" -l live_shat_persistence.log
rg -q 'LIVE_SHAT_PERSISTENCE_PASS' live_shat_persistence.log

# Real combined top with only PS/DMA and clock wizard stubbed.
files=()
for f in "$root"/rtl/*.sv; do
  case "$f" in *kr260_top.sv|*kr260_axil_top.sv|*kr260_fxlms_top.sv) ;; *) files+=("$f");; esac
done
for objective in 0 1; do
  xrun -64bit -sv -top tb_shared_anc_top +define+ENGINE_OBJECTIVE=$objective \
    "$root/tb/tb_shared_anc_top.sv" "$root/tb/shared_anc_stubs.sv" "${files[@]}" \
    -l "shared_anc_top_objective${objective}.log"
  rg -q '^SHARED_ANC_TOP_PASS' "shared_anc_top_objective${objective}.log"
done
for objective in 1 2; do
  python3 "$root/sim/anc_engine/run_reference.py" --q24 --objective "$objective" --generate-only
  xrun -64bit -sv -top tb_anc_engine_core +define+ENGINE_Q=24 +define+ENGINE_LEGACY=0 \
    +define+ENGINE_OBJECTIVE=$objective "$root/tb/tb_anc_engine_core.sv" "$root/rtl/anc_engine_core.sv" \
    +vectors="$out/engine_q24_objective$objective/vectors.txt" -l "objective$objective.log"
  rg -q '^ANC_ENGINE_BITEXACT_PASS' "objective$objective.log"
done

echo "PASS"
