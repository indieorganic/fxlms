# FXE2 implementation and verification

See [design, interface and limits](../../../docs/anc_engine_fxe2.md).

- `build_hashes.json`: final RTL/tool/bundle/XSA hashes; final image begins `7fa9cb52`.
- `timing.rpt`, `utilization.rpt`: final Vivado implementation evidence.
- `units.txt`, `q24_reference.txt`, `recorded_reference.txt`: regression evidence.
- `guard_output_test.txt`: protection latch enforces zero at the DAC output stage.
- `config_test.txt`: gain/polarity scaling, clipping rejection and version gate.
- `deployment.json`, `silent_validation.json`: real aarch64 board validation.
- `runtime_mu.log`: nondefault mu=12345 accepted/read back, silent hardware run.
- `summary.json`, `*_markers.txt`, `*_guard.json`, WAVs: bounded physical trials.
- `hardware_replay.json`: recorded-input C replay matches all original final
  telemetry, sample/update counts, maximum update and peak weight exactly.
- `acoustic_result.png`: raw error RMS/spectra; weak stimulus, no attenuation claim.
- `initial_load_filter_failure/`: rejected first-build evidence. Its coefficient
  filter accidentally drove the register-block output; Phase4 caught the bug.

The old FXE1 app/bundle is retained. The final FXE2 app is loaded on .226, with
ANC off and output muted. At the end of these initial trials the host master was raw 62/65536 (displayed
0%), discovered in the final audit. The corrected repeat restores 75% and
is saved separately in `../2026-10-14_anc_engine2_75pct/`.
Both initial trials passed transport/protection checks but **are invalid for
acoustic comparison because the host master was nearly zero**. Error-band energy at the requested tone was small
relative to background; use these as functional checks only.

## Repeat

With network/audio access, from repository root:

```bash
/usr/bin/python3 lab/results/2026-10-14_anc_engine2/deploy_board.py
/usr/bin/python3 lab/results/2026-10-14_anc_engine2/validate_board.py
/usr/bin/python3 lab/results/2026-10-14_anc_engine2/check_runtime_mu.py
/usr/bin/python3 lab/results/2026-10-14_anc_engine2/replay_board.py
/usr/bin/python3 lab/results/2026-10-14_anc_engine2/plot_results.py
```

Deployment requires the matching local bundle; it compiles the tool on-board
and loads the separate engine2 app without replacing engine1. UIO devices are
discovered by name. Validation is silent, including 30 seconds of DDR capture.

For a new physical run, copy `run_acoustic.py` and `guard_capture.py` into a
**new sibling results directory**, then invoke the copied runner. It performs
fresh identification and 200/500 Hz trials, leaving physical speaker controls
and host volume unchanged. It refuses to overwrite an existing summary;
`--resume` retains the previous identification and skips completed trials.
The external guard bounds DAC peak and duration; the FPGA independently guards
raw error peak, growth and high-frequency growth. A guard trip stops the test.
Before using results as attenuation measurements, verify that both microphone
recordings clearly contain the intended host tone above the background.

Corrected-volume repeat: **32.32 dB at 200 Hz, 25.29 dB at 500 Hz** tone
reduction, with off-state recovery and no clipping or guards. See
[the repeat evidence](../2026-10-14_anc_engine2_75pct/README.md).
