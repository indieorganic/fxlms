# anc-engine TCAR mu tuning — 2026-10-15

## Decision

Recommended mu: **24576**. Retain the current default; the candidate did not meet the predefined confirmation criterion.

The screening winner was 32767. On the held-out excerpt, its median 180–1000 Hz reduction was 0.400 dB versus 0.448 dB for default 24576: a difference of -0.049 dB. Paired differences were +0.004 and -0.101 dB. Only two confirmation trials per setting were run; this is a bounded tuning exercise, not a statistical generalization.

No FPGA or tool-source default was modified. The recommendation applies to this tested setup and source. A fresh tool invocation otherwise continues to use its existing default mu 24576. ANC and playback are stopped.

## Protocol

See `plan.md` and `selection.json`. Five screening runs used mu 24576, 8192, 32767, 4096, 16384 in that order. The strongest eligible non-default candidate was compared against 24576 in two confirmation repetitions with reversed order. Confirmation required >=0.5 dB median benefit across 180–1000 Hz, positive paired benefit in both repetitions, no clipping/guard/transport failure, and no >1 dB high-frequency growth. This criterion was saved before confirmation.

- Board 192.168.2.226, FXE3; register and DMA UIO discovered dynamically.
- Same-day fresh error SHAT reused from `../2026-10-15_tcar_three_core/calibration/error_shat.hex`; no subsequent physical setup change reported.
- Identification metadata: DAC +0.03125, error gain 0.5. Live output gain +0.015625, both input gains 0.5. Effective SHAT scale 0.5.
- Limiter 65536 Q23, external DAC guard 58982, existing hardware raw-error protection unchanged. No gain increase.
- Host analog speaker master 75%, unity stream volume; verified throughout recordings.
- Screening: first 45 s of TCAR, mono 24 kHz, 180–1000 Hz filtered, 6% PCM peak.
- Confirmation: TCAR seconds 45–90, same filter and constant amplitude scale; peak 5.214%, RMS 0.838%. Separate source section was not used to select the candidate.
- Every run starts with zero adaptive weights. Each has its own matched 30-second ANC-off playback and 30-second ANC capture: 3 s before, 24 s adaptive, 3 s after.
- Primary score: final eight seconds of ANC versus the corresponding time window in the matched OFF replay. Positive dB means quieter. Early-OFF/late-ON values are retained as legacy diagnostics, not scored because TCAR loudness changes with time.

## Measurements

| Phase | Mu Q15 | Valid | 180–1000 Hz dB | 180–300 Hz dB | Overall dB | 4–12 kHz dB | Reference band change dB |
|---|---:|---|---:|---:|---:|---:|---:|
| screen | 24576 | yes | +0.623 | +0.789 | +0.588 | +0.647 | +0.207 |
| screen | 8192 | yes | +0.413 | +0.638 | +0.241 | -0.018 | +0.232 |
| screen | 32767 | yes | +0.665 | +1.112 | +0.488 | +0.091 | +0.125 |
| screen | 4096 | yes | +0.215 | +0.413 | +0.092 | -0.064 | +0.251 |
| screen | 16384 | yes | +0.445 | +0.717 | +0.342 | -0.021 | +0.134 |
| confirm | 24576 | yes | +0.470 | +0.685 | +0.412 | +0.161 | +0.108 |
| confirm | 32767 | yes | +0.475 | +0.739 | +0.458 | +0.142 | -0.139 |
| confirm | 32767 | yes | +0.325 | +0.499 | +0.324 | +0.108 | -0.118 |
| confirm | 24576 | yes | +0.427 | +0.633 | +0.341 | +0.155 | -0.147 |

## Limits and diagnostics

Reference-band changes are shown to expose source/background differences between paired replays. Subtracting those changes gives a diagnostic reference-adjusted score in analysis.json, but acoustic feedback can itself alter the reference, so that correction is not independent proof of cancellation. Playback and capture are not hardware-trigger synchronized; their identical startup/preflight sequence does not guarantee sample-exact alignment. Ambient periodic noise and weak excitation at higher frequencies remain limiting factors.

Capture validity requires valid markers, no guard trip, no clipping, no host-volume changes and a successful tool exit. Engine mu readback, saturation/clamp/limiter counters and output peaks are preserved in the markers and analysis.json. This experiment tunes mu only; it does not evaluate new adaptation objectives, filter lengths, gains or leakage. A lack of meaningful improvement does not prove mu cannot help under other physical conditions.

## Reproduce and inspect

- `acoustic/run_tuning.py`, `acoustic/plan.json`: complete ordered hardware plan and runner. Fresh directory required; --resume skips completed trials. Network and host-audio access required.
- `calibration/error_shat.hex`: exact measured path used in all runs.
- `acoustic/*_off_*.wav`: matched OFF recordings; `*_left.wav` / `*_right.wav`: ANC recordings; marker/guard files retain validity and diagnostics.
- `prepare_validation.py`, `validation_provenance.json`: held-out audio preparation.
- `select_confirmation.py`: screening selection and saved criterion.
- `analyze.py`, `report.py`: regenerate tables, plot and recommendation with /usr/bin/python3.
- `mu_comparison.png`, `analysis.json`, `recommendation.json`: results.

TCAR source attribution: DEMAND, Joachim Thiemann, Nobutaka Ito, Emmanuel Vincent, https://zenodo.org/records/1227121. Audio and adaptations are CC BY-SA 3.0, https://creativecommons.org/licenses/by-sa/3.0/. Full original-source attribution: ../2026-10-15_tcar_check/source/ATTRIBUTION.md.

No commit was made.
