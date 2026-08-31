# Unused RTL

These RTL sources are retained for reference but are not compiled by the
primary `sim/run_x` regression or the current Vivado FPGA top level.  The
active 24 kHz simulation uses `anc_fxlms_24k_bram.sv`, `nlms_gain_div_q23.sv`,
and `udiv64_seq.sv`.

Moved here:

- `anc_all.sv`
- `anc_fxlms_24k_bram_1.sv`
- `anc_fxlms_24k_core_1.sv`
- `anc_pcm_dma_axi64.sv`
- `anc_fxlms_24k_bram_single_mac.sv` -- the active core before the
  two-shared-MAC refactor (`docs/two_shared_macs_fxlms_plan.md`). Verified
  bit-exact equivalent of the current `anc_fxlms_24k_bram.sv` (identical
  `sim/run_x` output on the full 48000-sample regression, including an
  identical, pre-existing small divergence between the RTL-learned
  identification coefficients and MATLAB's `shat_final` that predates the
  refactor). Kept as a reference and rollback point; module name and port
  list match the current core exactly.

The files are kept as historical/alternative implementations and can be
restored to an individual simulation file list when needed.
