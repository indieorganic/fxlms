#!/usr/bin/env bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/../../.." && pwd)
rtl="$repo/kr260_dma/fpga/rtl"
tb="$repo/kr260_dma/fpga/tb"
out="${DRAIN_SIM_OUT:-/tmp/fxlms_drain_regression}"
mkdir -p "$out"
run_tb() {
  local top=$1
  shift
  verilator --binary --timing -Wno-fatal --top-module "$top" --Mdir "$out/$top" \
    "$tb/$top.sv" "$@" > "$out/${top}_build.log" 2>&1
  "$out/$top/V$top" +vectors="$repo/matlab/matlab_out_bittrue_fixed_v2_24k" > "$out/$top.log" 2>&1
}
core=("$rtl/fxlms_core_arbiter.sv" "$rtl/anc_fxlms_24k_bram.sv" "$rtl/nlms_gain_div_q23.sv" "$rtl/udiv64_seq.sv")
run_tb tb_live_mode_drain "${core[@]}" "$rtl/audio_fault_monitor.sv"
rg -q '^LIVE_MODE_DRAIN_PASS' "$out/tb_live_mode_drain.log"
run_tb tb_live_shat_persistence "${core[@]}" "$rtl/fxlms_live_stream.sv" "$rtl/audio_cdc_fifo.sv" "$rtl/audio_output_stage.sv" "$rtl/peak_meter.sv"
rg -q '^LIVE_SHAT_PERSISTENCE_PASS' "$out/tb_live_shat_persistence.log"
run_tb tb_phase5_units "$rtl/audio_fault_monitor.sv" "$rtl/audio_cdc_fifo.sv" "$rtl/audio_output_stage.sv"
rg -q '^PHASE5_UNITS_PASS' "$out/tb_phase5_units.log"
echo MODE_DRAIN_RTL_PASS
