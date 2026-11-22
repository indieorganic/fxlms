# WAV test corpus

Real-noise recordings used by the KR260/ANC3 acoustic tests:
`airplaneinterior.wav`, `citynoise.wav`, `citypark.wav`, `factoryfan.wav`.

`synthetic_noise_mono_24khz_24bit.wav` is a deterministic 0.5-second file
(24 kHz, mono, 24-bit PCM) that combines sine tones with seeded broadband noise
for DMA/FxLMS loopback testing. The other synthetic variants (8/16 kHz and other
bit depths) were removed on 2026-11-22. Retrieve them from git history if needed.

Example:

```bash
./sw/phase2_wav_dma_test -i wave/synthetic_noise_mono_24khz_24bit.wav \
  -o /tmp/synthetic_out.wav
```
