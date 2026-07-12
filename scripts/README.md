Run with adaptation disabled first:


xrun -64bit -sv -access +rwc \
  rtl/fxlms_pkg.sv \
  rtl/fxlms_top_48k_aligned.sv \
  tb/tb_fxlms_top_48k_aligned_prod.sv \
  +VEC_DIR=./matlab_out_bittrue_48k \
  +NSAMP=72000 \
  +CTRL_LEN=2100 \
  +SHAT_LEN=1500 \
  +S_LEN=1500 \
  +PCT_TOL=5 \
  +ABS_TOL_LSB=64 \
  +ADAPT_ENABLE=0 \
  +PRELOAD_SHAT=1 \
  +PRELOAD_S=1


  What you should expect in that run:

- y_out may still be wrong if the control FIR order is off

- xf_out should improve dramatically if shat_mem was the issue

- ysec_out should improve dramatically if s_mem/S_LEN was the issue

- e_out should follow ysec_out

After that, rerun with:  +ADAPT_ENABLE=1
