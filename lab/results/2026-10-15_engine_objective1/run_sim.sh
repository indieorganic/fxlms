#!/usr/bin/env bash
set -eo pipefail
source /home/harry/xc2403.env -64bit
root=/data/fxlms/kr260_dma/fpga
cd /data/fxlms/lab/results/2026-10-15_engine_objective1
files=()
for f in "$root"/rtl/*.sv; do
 case "$f" in *kr260_top.sv|*kr260_axil_top.sv|*kr260_fxlms_top.sv) ;; *) files+=("$f");; esac
done
for objective in 0 1; do
 xrun -64bit -sv -top tb_shared_anc_top +define+ENGINE_OBJECTIVE=$objective "$root/tb/tb_shared_anc_top.sv" "$root/tb/shared_anc_stubs.sv" "${files[@]}" -l "top_objective${objective}.log"
 rg -q '^SHARED_ANC_TOP_PASS' "top_objective${objective}.log"
done
xrun -64bit -sv -top tb_anc_engine_guard "$root/tb/tb_anc_engine_guard.sv" "$root/rtl/anc_engine_core.sv" "$root/rtl/audio_output_stage.sv" -l guard.log
rg -q '^ANC_ENGINE_GUARD_PASS' guard.log
