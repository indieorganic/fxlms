# Project rules

This is a SystemVerilog/Verilog IP project for ANC, using a FxLMS algorithm of matlab model.

Verilog Simulator:
- Use Cadence Xcelium with xrun.
- Main regression command:
  cd sim; run_x
  
Matal model:
cd matlab
1.run gen_fxlms_online_path_id_bittrue_fs_fixed_v2.m to get PATH Coefficients
2.run sweep_fxlms_online_path_id_bittrue_fs_fixed_v2.m for FxLMS ANC simulation at 8K/16K/2K sampling rate 

