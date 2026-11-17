# ANC3 separate three-core project — 2026-11-17

Project: `kr260_dma/fpga/kr260_anc3/kr260_anc3.xpr`.
Top: `kr260_anc3_top`. Version: `ANC3` (`0x414e4333`).
Build instructions and interface: `docs/kr260_anc3_project.md`.

Synthesis confirms exactly these ANC controllers, with no Aurras instance:

| Core | Synthesized instance | Mode |
|---|---|---:|
| anc_fxlms_24k_bram | core_arb_i/core | 2 |
| anc_engine_core | engine_i | 6 |
| reference_only_fir_core | reference_i/core | 7 |

Mode 5 is reserved and muted; coefficient bank 1 reads zero. WAV/DMA,
Phase4 and supported synchronized capture modes remain present.

Vivado 2024.2 routed timing meets all user constraints: setup **1.283 ns**,
hold **0.010 ns**, pulse-width **3.500 ns**, zero failing endpoints.
`build_console.log` records the build; `core_inventory.txt`,
`timing_summary.rpt` and utilization reports are copied by the packager
only after bitstream/XSA generation and timing checks complete.
`app_anc3/manifest.json` records the image and corresponding source hashes.

Verification passed:

- `rtl/anc3_reference.log`: reference coefficient loading/readback, exact
  output at 532 cycles, direct DAC mapping, error-input independence, mute,
  stale-command suppression, pre-limiter protection.
- `rtl/anc3_modes.log`: controller handover/response ownership among all
  three cores, reserved bank and mode behavior, engine guard retention,
  trace-output mux.
- `manifest_test.log`: one valid manifest and six deliberate mismatches.
- `decoder_test.log`: six tests, including ANC3 reference direct-DAC decoding.
- `image_version_test.log`: a regular mmap file models version registers;
  older/unknown versions are rejected, ANC3 status is accepted, and no
  mapped words change in any test.
- `aarch64_compile.json`: matching tool compiled on 192.168.2.226 using
  `-O2 -Wall -Wextra -Werror`; removed commands reject before device access.
  The host tool compiles with the same flags.

Reproduce the focused software checks after compiling the host tool:

```sh
gcc -O2 -Wall -Wextra -Werror -o /tmp/kr260_anc3_tool kr260_dma/sw/kr260_anc3_tool.c -lm -lpthread
python3 lab/results/2026-11-17_anc3_project/test_image_version.py
gcc -O2 -Wall -Wextra -Werror -o /tmp/anc3_manifest_test lab/results/2026-11-17_anc3_project/test_manifest.c -lm -lpthread
/tmp/anc3_manifest_test lab/results/2026-11-12_reference_only_real_noise/full.hex lab/results/2026-11-12_reference_only_real_noise/full_on.manifest
env -u LD_LIBRARY_PATH /usr/bin/python3 -m unittest discover -s lab/scripts/host_scripts/tests -p test_decode_reference_only.py
bash kr260_dma/fpga/sim/run_anc3.sh
```

The first project import failed because XML file entries preceded Vivado's
FileSet Filter element. The creation script was corrected, the project
regenerated, and the build rerun. The failed attempt is retained separately
as `initial_project_import_failure.log`.

No FPGA image was loaded and no ANC acoustic experiment was run. Board-side
work only uploaded and compiled the matching tool in its own directory.
Digital verification does not establish acoustic performance. Reference-only
coefficients remain explicitly loaded from a manifest; the offline improvement
experiment did not promote a new filter. Existing projects and bundles are
retained. No commit was requested for this task.
