# Repeated 440 Hz microphone gain check — 2026-10-02

After the user's adjustment, repeated the 30-second 440 Hz host tone at 6% PCM amplitude, with ANC disabled. Retrieved 720000 samples per raw microphone channel at 24 kHz / 24 bit. No recording overflow, live faults or clipped samples occurred. Host playback stopped after completion.

| Channel | Whole-record peak | Whole-record RMS | Clipped samples | Tone change vs previous check |
|---|---:|---:|---:|---:|
| ref_mic | -31.10 dBFS | -46.37 dBFS | 0 | +12.18 dB |
| err_mic | -21.60 dBFS | -32.97 dBFS | 0 | +12.99 dB |

Tone changes use the median of one-second 440 Hz projections over 2–28 seconds, compared with ../2026-10-02_140410_440hz_real_mics. This limits sensitivity to host/ADC clock drift. Whole-record peaks include transients, so the reference tone can increase while its maximum peak decreases. These are measured level changes, not calibrated analog gain measurements.

Both tone signals are stronger with no clipping. Reference pickup remains relatively low. This host-only recording does not establish headroom when the ANC speaker is also active; reidentify after the gain changes before running ANC. See summary.json for all per-second measurements and host_sink.txt for playback configuration.
