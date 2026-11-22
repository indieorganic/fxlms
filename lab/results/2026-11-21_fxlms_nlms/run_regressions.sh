#!/bin/bash
# Regressions affected by the NLMS change, written to this directory (the
# standard scripts write into tracked sim/results and 2026-11-17 evidence).
# Commands are copied from kr260_dma/fpga/sim/run_units.sh and run_anc3.sh.
set -eo pipefail
source /home/harry/xc2403.env -64bit
repo=/data/fxlms; root=$repo/kr260_dma/fpga; out=$repo/lab/results/2026-11-21_fxlms_nlms/regressions
mkdir -p "$out"; cd "$out"
pass(){ grep -q "$1" "$2" && echo "PASS $2" || { echo "FAIL $2"; exit 1; }; }
# Phase4 48000-sample MATLAB bit-exact, legacy-parameter arbiter and NLMS_ENABLE=1 arbiter.
p4=("$out/tb_phase4_integration_modeafterreset.sv" "$root/rtl/fxlms_closed_loop_stream.sv" "$root/rtl/secondary_path_fir.sv"
    "$root/rtl/axil_phase4_bridge.sv" "$root/rtl/fxlms_core_arbiter.sv" "$root/rtl/anc_fxlms_24k_bram.sv"
    "$root/rtl/udiv64_seq.sv" "$root/rtl/nlms_gain_div_q23.sv")
timeout 900 xrun -64bit -sv -timescale 1ns/1ps -top tb_phase4_integration "${p4[@]}" -l phase4_legacy_param.log >/dev/null
pass '^PHASE4_INTEGRATION_PASS' phase4_legacy_param.log
timeout 900 xrun -64bit -sv -timescale 1ns/1ps -top tb_phase4_integration "${p4[@]}" \
  -defparam tb_phase4_integration.core_arb_i.NLMS_ENABLE=1 -l phase4_nlms_enabled.log >/dev/null
pass '^PHASE4_INTEGRATION_PASS' phase4_nlms_enabled.log
# Live mode drain and SHAT persistence (from run_units.sh).
timeout 900 xrun -64bit -sv -top tb_live_mode_drain "$root/tb/tb_live_mode_drain.sv" "$root/rtl/fxlms_core_arbiter.sv" \
  "$root/rtl/anc_fxlms_24k_bram.sv" "$root/rtl/nlms_gain_div_q23.sv" "$root/rtl/udiv64_seq.sv" \
  "$root/rtl/audio_fault_monitor.sv" -l live_mode_drain.log >/dev/null
pass '^LIVE_MODE_DRAIN_PASS' live_mode_drain.log
timeout 900 xrun -64bit -sv -top tb_live_shat_persistence "$root/tb/tb_live_shat_persistence.sv" "$root/rtl/fxlms_live_stream.sv" \
  "$root/rtl/fxlms_core_arbiter.sv" "$root/rtl/anc_fxlms_24k_bram.sv" "$root/rtl/nlms_gain_div_q23.sv" \
  "$root/rtl/udiv64_seq.sv" "$root/rtl/audio_cdc_fifo.sv" "$root/rtl/audio_output_stage.sv" "$root/rtl/peak_meter.sv" \
  +vectors="$repo/matlab/matlab_out_bittrue_fixed_v2_24k" -l live_shat_persistence.log >/dev/null
pass 'LIVE_SHAT_PERSISTENCE_PASS' live_shat_persistence.log
# Legacy combined top (FXE3, NLMS_ENABLE=0 arbiter, new ports unconnected).
files=(); for f in "$root"/rtl/*.sv; do case "$f" in *kr260_top.sv|*kr260_axil_top.sv|*kr260_fxlms_top.sv) ;; *) files+=("$f");; esac; done
timeout 900 xrun -64bit -sv -top tb_shared_anc_top +define+ENGINE_OBJECTIVE=0 "$root/tb/tb_shared_anc_top.sv" \
  "$root/tb/shared_anc_stubs.sv" "${files[@]}" -l shared_anc_top_objective0.log >/dev/null
pass '^SHARED_ANC_TOP_PASS' shared_anc_top_objective0.log
# ANC3 focused regression (from run_anc3.sh).
files=(); for f in "$root"/rtl/*.sv; do case "$f" in *aurras*|*kr260_top.sv|*kr260_axil_top.sv|*kr260_fxlms_top.sv|*kr260_axil_dma_top.sv) ;; *) files+=("$f");; esac; done
for tb in anc3_reference anc3_modes; do
  timeout 900 xrun -64bit -sv -top tb_$tb "$root/tb/tb_$tb.sv" "$root/tb/shared_anc_stubs.sv" "${files[@]}" -l $tb.log >/dev/null
  pass '^ANC3_.*_PASS' $tb.log
done
echo ALL_REGRESSIONS_PASS
