# Synthetic WAV test corpus

These deterministic 0.5-second files combine sine tones with seeded broadband
noise for DMA/FxLMS loopback testing:

- `synthetic_noise_mono_16bit.wav` — 8 kHz, mono, 16-bit PCM
- `synthetic_noise_stereo_16bit.wav` — 16 kHz, stereo, 16-bit PCM
- `synthetic_noise_mono_24bit.wav` — 8 kHz, mono, 24-bit PCM
- `synthetic_noise_stereo_32bit.wav` — 16 kHz, stereo, 32-bit PCM
- `synthetic_noise_mono_24khz_16bit.wav` — 24 kHz, mono, 16-bit PCM
- `synthetic_noise_stereo_24khz_16bit.wav` — 24 kHz, stereo, 16-bit PCM
- `synthetic_noise_mono_24khz_24bit.wav` — 24 kHz, mono, 24-bit PCM
- `synthetic_noise_stereo_24khz_32bit.wav` — 24 kHz, stereo, 32-bit PCM

Example:

```bash
./sw/phase2_wav_dma_test -i wave/synthetic_noise_mono_16bit.wav \
  -o /tmp/synthetic_out.wav
```
