# FxLMS output gain/polarity check — 2026-11-21

Follow-up to `../2026-11-21_anc3_random_noise/`, where FxLMS at −131072 Q23
raised the 180–1000 Hz error band by 0.51 dB in both repetitions. The
board, image, settings, stimulus (`random_noise_stimulus.wav`, seed 20261121, 0.04 FS) and
SHAT (`identify_b_shat.hex`, copied, no new identification) are identical. Only
the FxLMS output gain changes: **+131072, +65536, −65536** Q23. Two repetitions,
each `off, A, off, B, off, C, off`. Repetition 2 uses the reversed order.

## Validity

14/14 captures valid. There were no guard trips (maximum DAC peaks 4675–10698 Q23 against 58982),
no live faults and no clipping, and no configuration was auto-disabled.

**One disturbed baseline:** `noise_r1_off1` was about 0.6 dB louder on *both* mics
(error 0.885% versus about 0.825%, reference 0.766% versus about 0.724%). This points to an
external background event, not ANC. It contaminates the raw repetition-1 values for
+131072 and +65536 (bracket drift ±0.62 dB). The off-window-adjusted value only partly
compensates. The other 7 baselines are within 0.15 dB, and repetition 2 is clean
(bracket drift ≤0.06 dB).

## Results (180–1000 Hz error band, positive = reduction)

| FxLMS gain | Rep 1 raw / adjusted | Rep 2 raw / adjusted (clean) | Within-trial (r1, r2) |
|---|---:|---:|---:|
| +131072 | +0.12* / −0.00 | −0.19 / −0.16 | +0.18, +0.11 |
| +65536 | −0.73* / −0.14 | +0.10 / +0.08 | +0.06, +0.36 |
| −65536 | −0.16 / −0.15 | −0.20 / −0.24 | +0.15, +0.10 |
| −131072 (earlier run) | −0.51 / −0.55 | −0.51 / −0.57 | −0.17, −0.26 |

\* bracketed by the disturbed `r1_off1` baseline.

## Interpretation

- **None of the three new settings reduces the noise band.** All clean estimates fall
  within about ±0.25 dB of zero, within the trial-to-trial scatter.
- Reversing the sign removed the 0.5 dB growth seen at −131072, but produced no
  cancellation. Halving the gain at either sign also gave about 0 dB.
- So the output gain or sign does not explain FxLMS's poor result on this
  broadband noise. The cause more likely lies in the adaptation itself, for
  example a step size too small to converge within 24 s, SHAT scaling relative to the
  0.75 error gain, or reference/error coherence. It needs examining in the
  FxLMS diagnostics/model before further gain sweeps. This was not investigated here.
- In this session's random-noise test, reference-only (+2.0 dB) and anc-engine
  (+0.9 dB) remain the only cores that gave a repeatable reduction.

## Files

`run_test.py` (derived from the random-noise script; header explains changes),
`guard_capture.py`, `analyze.py` → `analysis.json`, `summary.csv`, `comparison.png`,
`baselines_spectra.png`; raw WAVs, markers, guard reports, `console.log`.

Final state: output gain 0, mute 1, CW_MODE 2, input gains 1.0/0.75; host playback
stopped, host master 50%. Not committed.
