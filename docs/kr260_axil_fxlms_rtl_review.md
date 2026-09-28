# KR260 AXI-Lite FxLMS RTL review

This review compares the FxLMS implementation under `kr260_dma/fpga/rtl` with the origin RTL under `rtl`. The KR260 port contains intentional implementation changes for XCK26 block-RAM inference and AXI-Lite integration, but those changes must preserve the origin's sample-by-sample fixed-point behavior.

## Confirmed behavioral mismatch

The KR260 `secondary_path_fir.sv` rewrite has an incorrectly aligned registered-read pipeline. The address mux presents a tap address from the current `idx`, the BRAM output is registered in the memory process, and `mac_raw` is registered in the main sequential process. The FIR then compensates with `idx >= 2` and `idx == S_LEN + 1`, but this does not align the first tap correctly.

Relevant code:

- BRAM address generation: `kr260_dma/fpga/rtl/secondary_path_fir.sv`, `DOT` address mux.
- Registered multiply: `kr260_dma/fpga/rtl/secondary_path_fir.sv`, `mac_raw <= sa_dout * ya_dout`.
- Accumulation and termination: the `DOT` state in the same file.

A reduced four-tap simulation reproduced the mismatch:

| Configuration | Origin RTL | KR260 RTL |
|---|---:|---:|
| `s_coef[0] = 0.5`, `y = 1000`, `d = 5000` | `e = 4500` | `e = 5000` |

The KR260 result loses the tap-0 contribution. This is an algorithmic error, not merely an added latency.

## Main-core risk

The same registered-memory structure and timing compensation are used in `anc_fxlms_24k_bram.sv` for ID and ANC dot products. The relevant paths are:

- `ID_DOT`: `u_hist`/`shat` addresses and the `mac0_raw`/`mac1_raw` accumulation.
- `ANC_DOT`: `x_hist`/`w_ctrl`/`shat` addresses and the `y_term`/`xf_term` accumulation.

Because the FIR reproducer already demonstrates an address-to-MAC alignment error, the main core must be compared against the origin with a reduced-parameter bit-accurate test before the KR260 port can be considered equivalent. Adding or removing one accumulation cycle alone is not a safe fix; the address prefetch, BRAM output, multiply, accumulation, and drain cycles need an explicit timing schedule.

## Integration mismatches

### Loopback reset value

The origin register bank resets `loopback_enable` to `1`. `kr260_axil_regs.sv` resets `loopback_ctrl_r` to zero, disabling loopback after reset. This changes the expected post-reset audio behavior.

### Loopback mode gating

The origin enables loopback only when the playback mode is selected. `kr260_axil_top.sv` selects the ADC loopback from `loopback_enable_a2` without also checking `mode`. A loopback register write can therefore bypass the FxLMS output while Phase 5 live ANC is selected.

### Reset mode

The origin register bank defaults to mode 3 (WAV playback). `kr260_axil_regs.sv` defaults to mode 2 (Phase 5 live ANC). This may be a deliberate KR260 product choice, but it is not origin-compatible behavior and should be documented as such.

### Mode 3 playback path

The KR260 arbiter intentionally keeps the shared FxLMS core idle in mode 3. The `kr260_axil_top.sv` top level does not instantiate an I2S WAV playback stream, so selecting mode 3 appears to produce no output unless the separate loopback path is enabled. If mode 3 is still part of the supported software interface, this is an incomplete port.

### Secondary-path coefficient-load timing

The KR260 FIR accepts `coef_load` only in its `IDLE` state. The origin implementation accepts the write independently of the FIR state. Software that writes coefficients before the walking clear completes can therefore lose writes on KR260 unless it explicitly waits for idle.

## Verification status and required follow-up

The KR260 Xcelium unit script was retried after sourcing `/home/harry/xc2403.env`, but `xrun` still terminated before elaboration with `Bad system call`. The repository's standalone FIR test was then run with Icarus:

- KR260 source: `FAIL: single-tap0 e uses most-recent y got=5000 expect=4500`.
- Origin source: `SECONDARY_PATH_FIR_PASS`.

This is a second reproduction using the checked-in testbench, in addition to the reduced four-tap test described above.

Before sign-off:

1. Add a reduced-size, cycle-documented reference test for `secondary_path_fir.sv` and `anc_fxlms_24k_bram.sv`.
2. Verify tap 0, tap 1, the last tap, and circular-buffer wraparound against the origin RTL.
3. Verify ID and ANC coefficient updates, not only output dot products.
4. Decide and document the intended reset values for mode and loopback.
5. Gate loopback with the intended mode, or explicitly document that it overrides FxLMS in every mode.
6. Either implement the mode-3 playback path or remove mode 3 from the KR260 AXI-Lite contract.

No RTL changes are included in this review document.
