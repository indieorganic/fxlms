#!/bin/bash
set -eo pipefail
source /home/harry/xc2403.env -64bit
repo=/data/fxlms
out=$repo/lab/results/2026-11-17_reference_only_improvement
fraction=$(/usr/bin/python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["coefficient_fraction"])' "$out/candidate_manifest.json")
mkdir -p "$out/rtl"
cd "$out/rtl"
xrun -64bit -sv -top tb_reference_only_replay +define+REFERENCE_TAPS=256 \
 "$repo/kr260_dma/fpga/rtl/reference_only_fir_core.sv" \
 "$repo/kr260_dma/fpga/rtl/reference_only_anc_stream.sv" \
 "$repo/kr260_dma/fpga/tb/tb_reference_only_replay.sv" \
 +coefs="$out/candidate.hex" +fraction="$fraction" +replay="$out/replay.txt" \
 +errors="$out/analysis_error.txt" -l candidate_replay.log
rg -q '^REFERENCE_ONLY_REPLAY_PASS' candidate_replay.log
