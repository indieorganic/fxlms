# Synthetic noise ANC with latest SHAT on kria139

Used identification `../2026-10-08_152646_kria139_path_identification_50pct/id_1_shat.hex`. Same host noise WAV: 300/440/600 Hz tones plus 180–1000 Hz Gaussian noise, 6% PCM peak. ANC output gain -50%; reference/error input gains 0.5. Image: kr260_axil_dma_drain.

Capture: 3 seconds off / 24 seconds ANC / 3 seconds off; 720000 frames per microphone, 24 kHz, 24-bit. No clipping, live faults, recording overflow, or dropped frames. Playback completed and output disabled.

MATLAB measured equal two-second windows before ANC and near the end of ANC:

| Metric | Reduction dB (negative = increase) |
|---|---:|
| Overall error AC RMS | 0.487 |
| 300 Hz ±5 Hz | 1.269 |
| 440 Hz ±5 Hz | -0.013 |
| 600 Hz ±5 Hz | -0.050 |
| Non-tone 20 Hz–Nyquist | -0.502 |

Final off-baseline AC RMS changed 0.039 dB from initial baseline. Overall reduction was small, predominantly at 300 Hz; 440/600 Hz were essentially unchanged, and non-tone noise increased. This is not strong broadband cancellation. The non-tone metric includes room/device noise outside the injected band. The prior trial increased overall error 1.168 dB but used a different SHAT and had large baseline drift; this comparison does not establish a cause.

See `analysis.png`, `analysis.json`, `capture.json`, both microphone WAVs, and `matlab_output.txt`. Run `analyze_noise.m` in MATLAB to reproduce the recorded-data analysis. No closed-loop model simulation was performed.
