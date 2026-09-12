# Phase-IV FxLMS digital closed-loop test

`phase4_closed_loop_test` loads both the MATLAB-identified secondary-path
coefficients (`shat`) and the true secondary-path model (`s_true`) into the
FPGA, then streams the bit-true `x[n]`/`d[n]` vectors through the real AXI
DMA + `fxlms_closed_loop_stream` datapath and compares the captured
`y[n]`/`e[n]` streams against MATLAB's `y_q23_int.txt`/`e_q23_int.txt`
bit-exactly. Unlike `phase3_replay_test`, `e[n]` is not supplied by
software: it is computed on-chip by `secondary_path_fir` from the core's own
`y[n]`, so this is the first hardware test that actually closes the loop
around real FPGA output rather than replaying a precomputed residual (see
"What this does and does not verify" in `README_phase3_replay.md`).

This requires the RTL's `DPLANT_COEF_ADDR`/`DPLANT_COEF_DATA`/`MODE` AXI-Lite
registers and the `fxlms_closed_loop_stream`/`secondary_path_fir` modules
(see `rtl/axi_control_regs.sv`, `rtl/fpga_top.sv`), so rebuild the bitstream
from the current `rtl/` sources before testing on hardware — a bitstream
built before this change has no digital-plant coefficient path or `MODE`
register and will not route the DMA stream to the Phase 4 wrapper.

## Device tree

No new UIO region is needed: Phase 4 reuses the same control-register, AXI
DMA, and reserved-buffer UIO mappings as Phase 3 (`phase3_ctrl_regs`,
already in `system-user-uio-dma.dtsi`). If your board is already set up to
run `phase3_replay_test`, it is already set up to run this tool.

## Running

```sh
cd sw
make phase4_closed_loop_test

sudo ./phase4_closed_loop_test \
    -k ../matlab/matlab_out_bittrue_fixed_v2_24k/shat_final_q23_hex.txt \
    -p ../matlab/matlab_out_bittrue_fixed_v2_24k/s_true_q23_int.txt \
    -x ../matlab/matlab_out_bittrue_fixed_v2_24k/x_q23_int.txt \
    -d ../matlab/matlab_out_bittrue_fixed_v2_24k/d_q23_int.txt \
    -y ../matlab/matlab_out_bittrue_fixed_v2_24k/y_q23_int.txt \
    -e ../matlab/matlab_out_bittrue_fixed_v2_24k/e_q23_int.txt \
    -o y_hw_q23.txt -r e_hw_q23.txt \
    -c /dev/uio5 -u /dev/uio4 -b /dev/uio6 \
    -s /sys/class/uio/uio6/maps/map0
```

`-k` is the FxLMS core's `shat` coefficients (24-bit hex, one per line,
matching `shat_final_q23_hex.txt`). `-p` is the digital-plant's `s_true`
coefficients — MATLAB only emits these as decimal Q23 ints
(`s_true_q23_int.txt`), not hex, so `-p` reads decimal directly (unlike
`-k`). `-x`/`-d` are the input vectors (disturbance `d[n]` replaces Phase
3's precomputed `-e`, since `e[n]` is now computed in hardware); `-y`/`-e`
are the reference outputs to compare against; `-o`/`-r` optionally save the
captured `y[n]`/`e[n]` streams to files. Substitute the discovered UIO
indices for `-c`/`-u`/`-b`/`-s` if they differ from the defaults (see
`README_phase3_replay.md` for how to discover them). `-n` limits the run to
the first N samples for a quick check before committing to the full
48000-sample file; `-t` sets the per-chunk DMA timeout in milliseconds.

The program prints `Y_COMPARE`/`E_COMPARE` lines with the mismatch count,
mean absolute error, and max absolute error for each stream (mirroring
`sim/rtl_dump/tb_status.log`), then `PHASE4_CLOSED_LOOP: PASS` only if both
streams match MATLAB's reference exactly, or `FAIL` otherwise.

Like `phase3_replay_test`, this pulses `DMA_RESET` (control register `0x08`)
before loading coefficients, since the core and both stream wrappers only
reset on `dma_resetn` (asserted at bitstream load, not at process start) —
see `README_phase3_replay.md` for why this is required on every run.

## Verification status

The RTL added for this path (`err_valid`/`ANC_ERR_WAIT` in
`anc_fxlms_24k_bram`, `secondary_path_fir`, `fxlms_closed_loop_stream`, the
`axi_control_regs`/`fpga_top` additions) has been verified bit-exact against
the MATLAB reference at the RTL-simulation level only (Xcelium, full
48000-sample regression and standalone module-level testbenches), matching
the scope used for the earlier two-shared-MAC refactor. The integrated
`fpga_top.sv` stream router has been checked only by elaboration against a
stub for the Vivado-generated `design_1` block, not by a full Vivado MPSoC
VIP simulation — this program is the first exercise of the real hardware
path.
