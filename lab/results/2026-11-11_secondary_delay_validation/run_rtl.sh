#!/bin/bash
set -eo pipefail
source /home/harry/xc2403.env -64bit
root=/tmp/kr260_delay_capture_20261111
repo=/data/fxlms
out=$repo/lab/results/2026-11-11_secondary_delay_validation
cd "$out"
files=()
for f in "$root"/rtl/*.sv; do
 case "$f" in *kr260_top.sv|*kr260_axil_top.sv|*kr260_fxlms_top.sv) ;; *) files+=("$f");; esac
done
xrun -64bit -sv -top tb_delay_capture_top "$out/tb_delay_capture_top.sv" "$repo/kr260_dma/fpga/tb/shared_anc_stubs.sv" "${files[@]}" -l delay_capture_top.log
rg -q '^DELAY_CAPTURE_TOP_PASS' delay_capture_top.log
