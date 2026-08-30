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

The files are kept as historical/alternative implementations and can be
restored to an individual simulation file list when needed.
