#!/bin/bash
set -eo pipefail
source /home/harry/xc2403.env -64bit
repo=/data/fxlms
out=$repo/lab/results/2026-11-11_three_signal_replay
vectors=${1:-$out/replay/replay_vectors.txt}
shat=${2:-$out/capture_shat.hex}
frames=${3:-4096}
log=${4:-replay_rtl.log}
cd "$out"
xrun -64bit -sv -top tb_fxlms_recorded_replay "$repo/kr260_dma/fpga/tb/tb_fxlms_recorded_replay.sv" "$repo/kr260_dma/fpga/rtl/anc_fxlms_24k_bram.sv" "$repo/kr260_dma/fpga/rtl/nlms_gain_div_q23.sv" "$repo/kr260_dma/fpga/rtl/udiv64_seq.sv" +vectors="$vectors" +shat="$shat" +frames="$frames" -l "$log"
rg -q '^RECORDED_REPLAY_PASS' "$log"
