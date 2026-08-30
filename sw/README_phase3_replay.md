# Phase-III FxLMS replay test

`phase3_replay_test` loads the MATLAB-identified secondary-path coefficients
into the FPGA core, then streams the bit-true `x[n]`/`e[n]` ANC vectors
through the real AXI DMA + `fxlms_replay_stream` datapath and compares the
captured `y[n]` stream against MATLAB's `y_q23_int.txt` bit-exactly. It is the
hardware-in-the-loop counterpart of `sim/run_x`'s ANC-phase check
(`tb_anc_fxlms_24k_merged.sv`): both feed the same input vectors and both
isolate the ANC datapath by loading a known-good `shat` rather than running
online identification first.

This requires the RTL's new `COEF_ADDR`/`COEF_DATA` AXI-Lite window (see
`rtl/axi_control_regs.sv`), so rebuild the bitstream from the current `rtl/`
sources before testing on hardware — a bitstream built before this change has
no coefficient-load path and `fxlms_replay_stream` will silently run ANC with
`shat` all-zero (`y[n]` will read back as all zero).

## Device tree

Add a third UIO region for the FxLMS control registers alongside the existing
Phase-II DMA and buffer regions. `system-user-uio-dma.dtsi` already contains
this node (`phase3_ctrl_regs` at `0xA0000000`, size `0x10000`); copy its
contents into PetaLinux's `system-user.dtsi` as before. All three regions can
share the same 16 MiB reserved DDR window and kernel config described in
`README_phase2_dma_uio.md`.

After rebuilding and booting PetaLinux, identify the UIO indices by name:

```sh
for u in /sys/class/uio/uio*; do
    printf '%s: ' "$(basename "$u")"
    cat "$u/name"
done
```

## Running

```sh
cd sw
make phase3_replay_test

sudo ./phase3_replay_test \
    -k ../matlab/matlab_out_bittrue_fixed_v2_24k/shat_final_q23_hex.txt \
    -x ../matlab/matlab_out_bittrue_fixed_v2_24k/x_q23_int.txt \
    -e ../matlab/matlab_out_bittrue_fixed_v2_24k/e_q23_int.txt \
    -y ../matlab/matlab_out_bittrue_fixed_v2_24k/y_q23_int.txt \
    -o y_hw_q23.txt \
    -c /dev/uio2 -u /dev/uio0 -b /dev/uio1 \
    -s /sys/class/uio/uio1/maps/map0
```

Substitute the discovered UIO indices for `-c` (control registers), `-u`
(AXI DMA registers), and `-b`/`-s` (reserved DMA buffer) if they differ from
the defaults. `-n` limits the run to the first N samples for a quick check
before committing to the full 48000-sample file; omit it to replay everything.

The program prints `PHASE3_REPLAY: PASS` when every captured `y[n]` matches
MATLAB's reference exactly, or `FAIL` with the mismatch count, mean absolute
error, and max absolute error otherwise (mirroring the `Y_COMPARE` line in
`sim/rtl_dump/tb_status.log`).

The core and replay wrapper only reset on `dma_resetn`, which is otherwise
only asserted at bitstream load, so each run pulses `DMA_RESET` (control
register `0x08`) before loading coefficients. Without that pulse, a second
run in the same boot would inherit `w_ctrl`/`x_hist`/`xf_hist` and the
wrapper's `pending`/`valid_q`/`anc_started` state left over from the previous
run instead of starting from the same all-zero state the reference vectors
assume, and the comparison against `y_q23_int.txt` would diverge (this is
also why the FPGA's own reset button or a reboot "fixes" a run that just
failed: it re-establishes that zero state).

## What this does and does not verify

This replays `x[n]` and a precomputed `e[n]` together (open-loop, matching the
"deterministic vector replay" mode in
`docs/fpga_fxlms_verification_platform_plan.md` section 4.1): `e[n]` comes
from MATLAB's own closed-loop simulation, not from a live secondary path
around the FPGA's own `y[n]`. Because the ANC coefficient update at sample n
only depends on `x_hist` and the externally supplied `e[n]` — never on the
core's own `y[n]` — replaying MATLAB's exact `x[n]`/`e[n]` sequence reproduces
MATLAB's exact `y[n]` sequence bit-for-bit if the RTL is bit-true, without
needing a secondary-path model in hardware. It verifies the FxLMS ANC
datapath and coefficient adaptation; it does not close the loop around real
hardware output, which is Phase 4 (`docs/fpga_fxlms_verification_platform_plan.md`
section 4.2, still requiring the programmable secondary-path FIR).
