# ANC3 random-noise three-core comparison — 2026-11-21

Board 192.168.2.226, app `kr260_anc3` (`0x414e4333`), registers on `/dev/uio5` and DMA on `/dev/uio4`.
This follows the setup calibration in `../2026-11-21_setup_calibration/`.
The procedure is adapted from `../2026-11-17_anc3_real_noise/` (see `run_test.py` docstring).

## Stimulus and schedule

- Fresh **seeded Gaussian noise** (seed 20261121), 4th-order Butterworth band-pass
  **180–1000 Hz**, 40 s at 48 kHz, non-repeating, **0.04 FS peak**. This is the
  calibration noise level; 0.02 FS would have left the noise only about 6 dB above
  background. `random_noise_stimulus.wav` and its hash are in `stimuli.json`.
  The same file was played in every capture at a host master of 50%, verified every
  0.5 s while playback was open.
- Two repetitions. Each runs `off, A, off, B, off, C, off`, so every core has a
  baseline immediately before and after it. Repetition 1 order: reference, fxlms,
  engine. Repetition 2: reference, engine, fxlms.
- 30 s captures: 3 s off, 24 s ANC, 3 s off. Analysis window 5–26 s, error mic,
  180–1000 Hz.

## Settings

Input gains: reference 1.0, error **0.75**. Limiter 65536 Q23, external DAC guard 58982 Q23.
FxLMS output was −131072 Q23 and the engine output +131072 Q23, both the same as on 11-17.
Engine: mu 24576 and objective 0, with identification gain/error gain 0.015625/**0.75**.
Reference-only: the frozen 256-tap FIR (`2026-11-12_reference_only_real_noise/full.hex`),
enabled at 8388607. Both adaptive cores used the fresh `identify_b_shat.hex`
(two 20 s identifications at +131072: tap correlation **0.99928**, relative L2 **3.8%**).

## Validity

**14/14 captures valid** (+2 identifications). There were no guard trips (maximum DAC peaks:
FxLMS about 9800, reference about 7100, engine about 2700 Q23, all below 58982) and no `live_faults`.
Engine saturation was 0 with no engine guard trip, and reference-only reported 0 faults.
No raw clipping occurred. No core was auto-disabled.

**The ANC-off baselines were stable:** all 8 are within **0.05 dB** (error band
0.824–0.829% FS). The bracketing-baseline drift per trial was at most 0.04 dB.
The reference-mic band changed at most 0.03 dB between off and on. This removes the
several-dB drift problem of 11-17, so the corrections below are small.

## Results (180–1000 Hz error-mic band, positive = reduction)

| Core | Rep 1 | Rep 2 | Median (raw vs bracketing off) | Off-window adjusted | Within-trial off vs on |
|---|---:|---:|---:|---:|---:|
| Reference-only | +2.02 | +2.00 | **+2.01 dB** | +1.93 dB | +2.28 dB |
| anc-engine | +0.88 | +0.90 | **+0.89 dB** | +0.93 dB | +1.27 dB |
| FxLMS | −0.51 | −0.51 | **−0.51 dB** | −0.56 dB | −0.22 dB |

The repetitions agree within about 0.1 dB. With these settings the ranking is
reference-only > anc-engine > FxLMS, and **FxLMS slightly increased the error band**.
`within_trial` compares each trial's own 3 s off edges with its ANC-on window and
does not depend on the baselines.

## Interpretation and limits

- The reductions are modest (≤2 dB). This is not strong broadband cancellation.
- The comparison covers the current tested configurations, not tuned optima. The FxLMS
  gain/polarity (−131072) was carried over from 11-17, which used a different acoustic
  geometry and error gain 0.5. Its growth may reflect the sign or step size under the new
  setup, not an inherent limit. Check this before ranking FxLMS.
- Reference-only was not redesigned for the new mic/speaker placement.
- These results are for a single synthetic band-limited stimulus, two repetitions
  and one session. They are digital-capture measurements of the error mic only.

## Files

`run_test.py` (acquisition: refuses to overwrite, mutes on exit), `guard_capture.py`,
`analyze.py` → `analysis.json`, `summary.csv`, `comparison.png`,
`baselines_spectra.png`. Raw WAVs (left = reference, right = error), markers,
guard reports and volume checks are retained. `console.log` is the run log.

Final state: output gain 0, mute 1, CW_MODE 2, input gains 1.0/0.75; host playback
stopped, host master 50%. Not committed.
