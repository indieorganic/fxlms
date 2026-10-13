# Repeated synthetic noise ANC trial on kria139

Same settings and SHAT as `../2026-10-08_151738_noise2_kria139_fresh_shat_50pct`: SHAT from 2026-10-08_151607 identification, output gain -50%, input gains 0.5. Reused the same host WAV: 300/440/600 Hz tones plus 180–1000 Hz Gaussian noise, 6% PCM peak.

Recorded 3 seconds off / 24 seconds ANC / 3 seconds off, 720000 frames per microphone, 24 kHz, 24-bit. No clipping, live faults, recording overflow, or capture drops. Playback completed and ANC output disabled.

MATLAB baseline-versus-late-ANC measurements (equal two-second windows):

| Metric | Reduction dB (negative = increase) |
|---|---:|
| Overall error AC RMS | -1.168 |
| 300 Hz ±5 Hz | 3.622 |
| 440 Hz ±5 Hz | -3.828 |
| 600 Hz ±5 Hz | 0.151 |
| Non-tone 20 Hz–Nyquist | -6.043 |

Final off-baseline shifted -5.001 dB from initial baseline. This large drift limits attribution of the on/off difference solely to ANC. Overall error increased again (previous increase 2.008 dB), but frequency-specific behavior differs. No net cancellation was established. The non-tone metric includes room/device noise beyond the injected band.

See `analysis.png`, `analysis.json`, `capture.json`, both microphone WAVs, and `matlab_output.txt`. Run `analyze_noise.m` in MATLAB to reproduce recorded-data analysis; this is not a closed-loop model prediction.
