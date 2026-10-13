# Synthetic noise ANC trial on kria139

Used fresh SHAT from `../2026-10-08_151607_kria139_path_identification_50pct/id_1_shat.hex` with `kr260_axil_dma_drain`. Same host stimulus as the prior trial: 300/440/600 Hz tones plus 180–1000 Hz Gaussian noise, 6% PCM peak. Output gain -50% (existing reversed sign); reference/error gains 0.5.

Capture: 3 seconds off, 24 seconds ANC, 3 seconds off; 720000 frames/channel, 24 kHz, 24-bit. No clipping, live faults, recording overflow, or capture drops. Playback and ANC ended; output disabled.

MATLAB comparison of equal two-second baseline and late-ANC windows:

| Metric | Reduction (dB; negative means increase) |
|---|---:|
| Error AC RMS | -2.008 |
| 300 Hz ±5 Hz | -4.960 |
| 440 Hz ±5 Hz | -12.676 |
| 600 Hz ±5 Hz | -14.901 |
| Non-tone 20 Hz–Nyquist | 1.146 |

This trial increased overall and tonal error; it did not achieve cancellation. Final off-baseline AC RMS changed 1.555 dB from initial baseline, limiting direct attribution of changes solely to ANC. Previous trial had 4.953 dB overall reduction. Latest identification microphone peaks changed markedly (reference 22.04%, error 23.48% FS versus earlier 3.66% and 98.96%); these observations suggest changed acoustic/input conditions but do not establish their cause or a polarity error. No physical change was assumed or made by this script.

The non-tone metric includes noise outside the injected band. Analysis is recorded-data measurement, not a closed-loop model prediction. See `analysis.json`, `analysis.png`, `capture.json` and `matlab_output.txt`; rerun `analyze_noise.m` in MATLAB to reproduce.
