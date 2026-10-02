# New speaker: 300 Hz acoustic ANC test

The new speaker achieved **11.63 dB tone reduction** and **10.98 dB overall
error-mic RMS reduction** relative to the initial ANC-off baseline. The
late ANC-on tone was **13.26 dB below the subsequent ANC-off baseline**.
There was no microphone clipping, live fault, or recording overflow.

## Setup and procedure

- Board: 192.168.1.138, existing REC2 image.
- User confirmed ref_mic restored to left ADC; err_mic on right ADC.
- Fresh hardware identification for this speaker, not the previous speaker's
  delayed MATLAB model. Source: `../2026-10-02_162607_new_speaker_anc_preparation/`.
- Identification output gain +0.5; ANC output gain -0.5; input gains both 0.5.
  Output gain is a multiplier, not a constant 50%-full-scale DAC waveform.
- Host: 300 Hz tone, 6% digital peak, unchanged unity playback-stream volume.
- Three-second host-tone preflight verified a usable reference and no raw
  ADC clipping before enabling ANC.
- Capture: 3 s ANC off, 12 s ANC on, 3 s ANC off; 432000 stereo frames.

Identification completed with no live faults and no error-channel clipping
(raw error peak 0.298 full scale). The left channel had 295 clipped samples
during preparation, around the period of restoring microphone wiring; its
cause is not established. Identification uses the right error channel. Both
channels were separately checked without clipping during the host preflight
and remained unclipped throughout this ANC capture.

## Measured response

| Error-mic window | 300 Hz amplitude, full-scale fraction | RMS |
|---|---:|---:|
| Before ANC | 0.08715 | 0.06285 |
| Early ANC | 0.07599 | 0.05449 |
| Late ANC | 0.02284 | 0.01776 |
| After ANC | 0.10516 | 0.07472 |

The baseline after ANC was 1.63 dB above the baseline before ANC. This limits
precision of the attenuation number, but the ANC-on level is substantially
below both baselines. Reference tone changed -0.66 dB from pre-off to late-on;
the result should not be described as a perfectly stationary experiment.

Raw peak over the full capture: reference 0.03649 and error 0.22994 full scale;
clipped samples: zero in both channels. The capture command passed its
pre-cleanup live-fault check; final status also reports live_faults=0x0,
record overflow=0, capture_drop_count=0, and audio clock locked.

This is a successful single-tone acoustic trial, not broadband ANC acceptance.
Playback ended and the board's audio output was disabled by command cleanup.

## Evidence

`ref_mic.wav`, `err_mic.wav`, `shat.hex`, `markers.txt`, `summary.json`,
`preflight_left.wav`, `preflight_right.wav`, `session.log`, and per-stage logs
contain the evidence. `run_trial.py` reproduces the test using the identified
path referenced in `identification_source.txt`.
