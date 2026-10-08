# Synthetic noise ANC trial on kria139, 2026-10-08

Used the fresh identification from `../2026-10-08_142419_kria139_path_identification_50pct/id_1_shat.hex` and the loaded `kr260_axil_dma_drain` image. Reused the previous host noise WAV byte-for-byte: 300/440/600 Hz tones plus Gaussian noise band-limited to 180–1000 Hz, 6% PCM peak. ANC output gain -50% (existing reversed polarity), reference/error input gains 0.5.

Captured 30 seconds: 3 seconds ANC off, 24 seconds ANC on, 3 seconds off. Both raw microphone WAVs contain 720000 frames at 24 kHz, 24-bit. Zero live faults, recording overflow, capture drops, and clipped samples. Error peak was 0.1299665 FS. Playback and ANC are finished; output disabled.

MATLAB compared equal two-second windows before ANC and near the end of ANC, using hardware frame markers:

| Metric | Reduction (dB) |
|---|---:|
| Error AC RMS | 4.953 |
| 300 Hz band (±5 Hz) | 25.310 |
| 440 Hz band (±5 Hz) | 7.527 |
| 600 Hz band (±5 Hz) | 8.998 |
| Non-tone, 20 Hz to Nyquist | -1.545 |

Non-tone energy increased despite overall and tonal reduction; this does not establish broadband cancellation. The non-tone metric includes room/device noise outside the injected 180–1000 Hz band. Final off-baseline AC RMS changed -0.090 dB from the initial baseline.

The previous trial measured 2.681 dB overall reduction; this trial measured 4.953 dB. Different-day acoustic conditions and a new SHAT prevent attributing that difference solely to identification.

See `analysis.json`, `analysis.png`, `capture.json`, and `matlab_output.txt`. Reproduce analysis by running `analyze_noise.m` in MATLAB. These are measurements of the acoustic trial, not a closed-loop model prediction.
