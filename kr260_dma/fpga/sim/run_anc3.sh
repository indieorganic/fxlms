#!/bin/bash
set -eo pipefail
source /home/harry/xc2403.env -64bit
repo=$(cd "$(dirname "$0")/../../.." && pwd)
out=$repo/lab/results/2026-11-17_anc3_project/rtl
mkdir -p "$out"
cd "$out"
files=()
for f in "$repo"/kr260_dma/fpga/rtl/*.sv; do
 case "$f" in *aurras*|*kr260_top.sv|*kr260_axil_top.sv|*kr260_fxlms_top.sv|*kr260_axil_dma_top.sv) ;; *) files+=("$f");; esac
done
for tb in anc3_reference anc3_modes; do
 xrun -64bit -sv -top tb_$tb "$repo/kr260_dma/fpga/tb/tb_$tb.sv" \
 "$repo/kr260_dma/fpga/tb/shared_anc_stubs.sv" "${files[@]}" -l $tb.log
 rg -q '^ANC3_.*_PASS' $tb.log
done
