#!/bin/bash
# NLMS bit-exact RTL check (Xcelium). Usage: bash run_rtl.sh
set -eo pipefail
source /home/harry/xc2403.env -64bit
repo=/data/fxlms; here=$repo/lab/results/2026-11-21_fxlms_nlms; rtl=$repo/kr260_dma/fpga/rtl
cd "$here"
xrun -64bit -sv -top tb_fxlms_nlms "$repo/kr260_dma/fpga/tb/tb_fxlms_nlms.sv" "$rtl/fxlms_core_arbiter.sv" \
  "$rtl/anc_fxlms_24k_bram.sv" "$rtl/nlms_gain_div_q23.sv" "$rtl/udiv64_seq.sv" +dir="$here/vectors" -l rtl_nlms.log
grep -q '^FXLMS_NLMS_PASS' rtl_nlms.log
