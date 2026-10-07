# kria139 corrected-image 440 Hz ANC trial — 2026-10-07

Deployed the mode-drain fix to kria139 (192.168.1.139) as
`kr260_axil_dma_drain`, SHA-256
`d8a4d7ed9f76cecffa1e1303a97af0e1acda950513ea54d779d5a1d175f2ca03`.
Matching tool compiled on aarch64 under `~/kr260_axil_dma/drain_test/`.
Image hashes, selftest, clock and 513-frame recording passed. UIO nodes on
this board were registers uio5 / DMA uio4, discovered by name. Deployment:
`../2026-10-07_141750_kria139_drain_deploy/`.

Initial 75% path identification passed transport checks but clipped the raw
error ADC 85 times (reference had zero clipping). It was rejected before ANC
or host tone started. Reduced output to 50% and reidentified: no error clipping,
error peak 0.93775 FS. Accepted path source:
`../2026-10-07_142105_kria139_440hz_anc_50pct_preparation/`.
The high identification peak indicates limited analog headroom for that probe.

Host: 440 Hz, 6% PCM peak, unity stream gain; sink settings saved separately.
ANC: -0.5 output (reversed sign), reference/error input gains 0.5.
Capture: 3 s off / 12 s on / 3 s off, 24 kHz/24-bit, 432000 stereo frames.
Raw recordings: ref_mic.wav (left), err_mic.wav (right).

## Results

- Error-mic tone reduction: **42.63 dB**, initial baseline vs late ANC window.
- Error-mic total RMS reduction: **17.18 dB**.
- Error tone amplitudes: 0.0484002 before, 0.00035754 late ANC-on,
  0.0494183 after (full-scale units).
- Final baseline tone: +0.18 dB relative to initial baseline.
- Reference tone change during ANC: +0.43 dB.
- Zero clipped samples in both channels; error peak 0.09977 FS.
- Zero live faults, recording overflow and capture drops; clock remained locked.

The microphones show different responses in this trial, unlike the nearly
identical channels in the earlier .138 trials. This is one narrowband acoustic
trial; 42.63 dB describes the coherent 440 Hz component in the saved one-second
windows, not broadband attenuation. Exact frames and measurements are in
summary.json. Playback finished and ANC output was muted/disabled.
The old REC2 app and boot-default selection were retained. No commit made.
