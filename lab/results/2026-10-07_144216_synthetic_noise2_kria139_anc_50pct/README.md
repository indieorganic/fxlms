# Synthetic noise pattern 2 — kria139, 2026-10-07

## New pattern

Stationary tones at 300, 440 and 600 Hz (relative amplitudes 0.14/0.12/0.10,
phases 0/0.4/0.8 radians) plus Gaussian noise band-limited to 180–1000 Hz
(unscaled RMS 0.05). MATLAB rng(23); FFT band mask applied to a continuous
45-second signal. Both channels of the 24 kHz/16-bit host WAV carry the same
signal. Uniformly scaled to 6% PCM peak, RMS 0.0182 FS, with 50 ms endpoint
fades. Exact generation, scale and seed are saved in generate_stimulus.m and
stimulus.json. Unlike the earlier model mixture, all tones are above 240 Hz
and the random component occupies a limited band.

## Trial

Board kria139 / 192.168.1.139, corrected drain image. ANC output -50%, both
digital input gains 0.5. Reused the unclipped path estimate from
`../2026-10-07_142105_kria139_440hz_anc_50pct_preparation/`.
Host stream unity; sink settings saved in host_sink.txt. Raw capture:
3 seconds off / 24 seconds on / 3 seconds off, 24 kHz/24-bit,
720000 frames in each of ref_mic.wav and err_mic.wav.

## Measurement

Equal two-second initial-baseline and late-ANC windows, located with hardware
frame markers. DC removed for AC RMS; tone bands measured with a Hann PSD
integrated within +/-5 Hz. Complete values/bounds are in analysis.json.

- Error-mic overall AC RMS reduction: **5.28 dB**.
- Total RMS reduction: 5.69 dB.
- 300 Hz band reduction: **27.01 dB**.
- 440 Hz band reduction: **7.89 dB**.
- 600 Hz band reduction: **8.53 dB**.
- Non-tone spectrum (20 Hz–12 kHz, excluding the three tone bands): increased
  **1.04 dB**. This metric includes room/device noise outside the generated
  180–1000 Hz band; it does not isolate only the injected Gaussian component.
- Final baseline error AC RMS changed -0.06 dB versus initial baseline.
- Reference AC RMS changed -0.10 dB during ANC.
- No raw clipping, live faults, recording overflow or capture drops.

Cancellation is again mainly tonal; broadband improvement is not demonstrated.
This is one trial with a different spectrum, not a controlled comparison of
controller settings against the earlier noise pattern. Playback finished and
ANC output was muted/disabled. See analysis.png for time and spectral plots.
