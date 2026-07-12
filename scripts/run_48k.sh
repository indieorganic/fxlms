#!/usr/bin/env bash
source ~/verdi.env
source ~/xc2403.env
set -euo pipefail

VEC_DIR="${1:-./matlab_out_bittrue_48k}"

xrun -64bit -sv -access +rwc \
  rtl/fxlms_pkg.sv \
  rtl/fxlms_top_48k_aligned_patched.sv \
  tb/tb_fxlms_top_48k_aligned_prod_patched.sv \
  +VEC_DIR="${VEC_DIR}" \
  +NSAMP=72000 \
  +CTRL_LEN=2100 \
  +SHAT_LEN=1500 \
  +S_LEN=1500 \
  +PCT_TOL=5 \
  +ABS_TOL_LSB=64 \
  +FINAL_W_PCT_TOL=5 \
  +FINAL_W_ABS_TOL_LSB=64 \
  +EARLY_WINDOW=4000 \
  +STEADY_START=68000 \
  +STEADY_WINDOW=4000 \
  +CONV_CHECK_START=68000 \
  +PASS_MAX_FAILS=12000 \
  +ADAPT_ENABLE=1 \
  +PRELOAD_SHAT=1 \
  +PRELOAD_S=1 \
  +ENABLE_WAVES=1 \
  +ENABLE_LOG_CSV=1 \
  +ENABLE_STRICT_FATAL=1
