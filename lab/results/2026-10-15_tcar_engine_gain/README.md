# anc-engine TCAR output-gain sweep — 2026-10-15

## Decision

Recommended output gain **+0.015625 (`-g 131072`)** with mu 24576. Retain the baseline: the candidate did not show the required repeatable benefit. No FPGA or software defaults were changed.

Candidate gain 262144 produced 0.289 dB median 180–1000 Hz reduction on the separate validation excerpt; baseline gain 131072 produced 0.250 dB. Candidate benefit was +0.039 dB, with paired benefits +0.151 / -0.074 dB.

## Protocol

Screen output gains +0.0078125 / +0.015625 / +0.0234375 / +0.03125 (Q23 65536 / 131072 / 196608 / 262144) with mu fixed at 24576. Each trial has a matched 30-second ANC-off replay and 30-second ANC recording (3 s before, 24 s adaptive, 3 s after). Weights start at zero each run. Primary score is final eight seconds compared against the corresponding OFF window; positive dB means quieter. Early/late within-run scores remain in raw summary for diagnostics but are not used for comparison because TCAR loudness varies.

Reuse the same-day fresh secondary path from ../2026-10-15_tcar_three_core/calibration/error_shat.hex; no later physical setup change was reported. Identification metadata remains DAC +0.03125, error gain 0.5. The tool automatically scales effective SHAT for each live output gain and validates its upload. This verifies configuration, not independent acoustic model accuracy.

Fixed settings: board 192.168.2.226, FXE3; both mic gains 0.5; host analog sink at 75%, stream unity; limiter 65536, external DAC guard 58982, hardware physical-error guard unchanged. No protection limit increases.

Screening audio: TCAR first 45 seconds, mono 24 kHz, 180–1000 Hz filtered, normalized to 6% PCM peak. Confirmation audio: TCAR seconds 45–90 with the same filter and constant scaling (5.214% peak). Compare the selected nonbaseline candidate with baseline twice in reversed order on this separate excerpt. Selection and promotion criteria were saved before confirmation: >=0.5 dB median benefit, positive paired benefit in both repetitions, valid captures and <=1 dB high-frequency growth.

## Measurements

| Phase | Output gain Q23 | Valid | 180–1000 Hz dB | 180–300 Hz dB | Overall dB | 4–12 kHz dB | Reference band change dB |
|---|---:|---|---:|---:|---:|---:|---:|
| screen | 65536 | yes | +0.140 | +0.328 | +0.096 | -0.027 | +0.121 |
| screen | 131072 | yes | +0.567 | +0.886 | +0.448 | +0.203 | +0.229 |
| screen | 196608 | yes | +0.577 | +0.980 | +0.438 | +0.206 | +0.048 |
| screen | 262144 | yes | +0.643 | +1.152 | +0.515 | +0.254 | +0.104 |
| confirm | 131072 | yes | +0.225 | +0.236 | +0.214 | -0.110 | +0.071 |
| confirm | 262144 | yes | +0.376 | +0.673 | +0.426 | +0.858 | -0.231 |
| confirm | 262144 | yes | +0.201 | +0.444 | +0.146 | -0.243 | -0.063 |
| confirm | 131072 | yes | +0.275 | +0.436 | +0.218 | +0.053 | +0.075 |

## Interpretation and limits

This is a bounded gain sweep, not a statistical generalization. Matched playback starts follow the same sequence but are not hardware synchronized. Background and reference-level changes remain possible; reference-band change is shown in the table. The reference-adjusted diagnostic in analysis.json is not independent proof of cancellation because acoustic feedback can affect the reference. TCAR excitation is strongest at lower frequencies; these tests do not establish cancellation of the original unfiltered car spectrum.

Per-trial markers retain requested gain, actual engine mu, SHAT scaling, raw clipping validity, saturation/clamp counts, physical DAC peak and limiter count. Invalid or guard-tripped captures must not be treated as attenuation results. The unchanged limiter and guard constrain how much a gain increase can help.

## Files and reproduction

- acoustic/plan.json and run_gain.py: ordered hardware plan and runner; use a fresh directory or --resume to skip completed trials. Requires host audio and board network access.
- acoustic/tcar.wav and tcar_validation.wav: exact stimuli; calibration/error_shat.hex: exact input model.
- acoustic/*_off_*.wav: matched OFF captures; trial WAVs/markers/guard JSON: recorded evidence.
- analyze.py, select_confirmation.py, report.py: analysis, candidate selection and final report.
- analysis.json, recommendation.json, gain_comparison.png: summarized results.
- validation_provenance.json: separate-excerpt preparation details.

Source: DEMAND, Joachim Thiemann, Nobutaka Ito, Emmanuel Vincent, https://zenodo.org/records/1227121. Audio and adaptations: CC BY-SA 3.0, https://creativecommons.org/licenses/by-sa/3.0/. Full attribution and original download scope: ../2026-10-15_tcar_check/source/ATTRIBUTION.md.

## Final status

8 trials; all valid: True. Diagnostic sums: `{'engine_sat_out': 0, 'engine_sat_aux': 0, 'engine_w_clamps': 0, 'engine_guard_limiter_count': 0, 'engine_guard_trip': 0}`. Final controls (enable, gain, mute): `[0, 0, 1]`. Host playback stopped. No commit was made.
