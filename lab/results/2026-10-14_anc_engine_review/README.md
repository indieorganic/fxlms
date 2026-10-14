# anc-engine review evidence

Full findings, numerical derivation, prototype scope and next steps:
`../../../docs/anc_engine_port_review.md`.

The deployed Q14 port loses almost all low-level gradient increments to
rounding. The Q24 prototype retains fractions without changing nominal mu.
Its 24,000-frame recorded-input RTL/C test passes at 2059 clocks/sample.
Closed-loop model tests show potential cancellation but do not constitute
physical acceptance. The board, deployed image and production RTL/tool were
not changed. No acoustic test was performed in this review.

## Reproduction

From the repository root:

```bash
/usr/bin/python3 lab/results/2026-10-14_anc_engine_review/review.py
/usr/bin/python3 lab/results/2026-10-14_anc_engine_review/rtl_replay.py
/usr/bin/python3 lab/results/2026-10-14_anc_engine_review/closed_loop.py
/usr/bin/python3 lab/results/2026-10-14_anc_engine_review/plot_review.py
/usr/bin/python3 lab/results/2026-10-14_anc_engine_review/validate.py
```

Requires GCC, Verilator, Python NumPy/SciPy/Matplotlib. Scripts configure
temporary copies of the vendored upstream C, leaving originals unchanged.
They use the actual raw WAVs/markers/SHAT from
`../2026-10-14_three_core_tone_sweep_75pct/`. `replay.c` instruments updates
and supports fixed-error replay and modeled closed-loop feedback.

## Artifacts

- `replay_review.json`: nine full recorded-input replays for deployed Q14,
  same-step Q24, and larger-step Q14. Fixed recorded error cannot react to
  replay output; saturation in this test is not a closed-loop stability result.
- `hardware_replay_comparison.json`: eleven final telemetry values and sample
  count match the board at all nine tones. This is not a per-sample hardware
  output capture; per-sample equality is checked separately in RTL simulation.
- `rtl_replay.json`, `*_rtl_test.txt`, `*_rtl_compile.txt`: 24,000 outputs,
  twelve debug words per sample, and final weights compared for both versions.
- `anc_engine_q24_prototype.sv`: generated isolated RTL candidate, Apache-2.0
  derivative with source attribution. Not included in production build files.
- `closed_loop.json`: ideal fitted-tone, supervisor-isolation, path-mismatch,
  and repeated recorded-background simulations. Quantized zero residual is
  stored as null reduction with `quantized_zero_error=true`.
- `review_summary.png`: update-activity and modeled-error comparison.
- `validation_manifest.json`: source hashes and check summary.

The modeled plant uses the measured SHAT scaled by 0.5, the chosen live/ID
gain ratio, one additional feedback sample, and the existing output limiter.
Its physical accuracy and loop delay are unverified. Model results must not
be reported as acoustic attenuation. The modeled watchdog/supervisor still
need broader validation and redesign before audible deployment.
