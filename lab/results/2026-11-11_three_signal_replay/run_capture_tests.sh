#!/bin/bash
set -eo pipefail
source /home/harry/xc2403.env -64bit
repo=/data/fxlms
out=$repo/lab/results/2026-11-11_three_signal_replay
cd "$out"
xrun -64bit -sv -top tb_three_signal_capture "$repo/kr260_dma/fpga/tb/tb_three_signal_capture.sv" "$repo/kr260_dma/fpga/rtl/anc_trace_record_stream.sv" "$repo/kr260_dma/fpga/rtl/anc_replay_telemetry.sv" "$repo/kr260_dma/fpga/rtl/audio_cdc_fifo.sv" -l capture_unit.log
rg -q '^THREE_SIGNAL_CAPTURE_PASS' capture_unit.log
files=()
for f in "$repo"/kr260_dma/fpga/rtl/*.sv; do
 case "$f" in *kr260_top.sv|*kr260_axil_top.sv|*kr260_fxlms_top.sv|*kr260_axil_dma_top.sv) ;; *) files+=("$f");; esac
done
xrun -64bit -sv -top tb_delay_capture_top "$repo/lab/results/2026-11-11_secondary_delay_validation/tb_delay_capture_top.sv" "$repo/kr260_dma/fpga/tb/shared_anc_stubs.sv" "$out/kr260_axil_dma_top.sv" "${files[@]}" -l combined_top.log
rg -q '^DELAY_CAPTURE_TOP_PASS' combined_top.log
