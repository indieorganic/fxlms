# Microphone check: signal recovered on second battery retry

Repeated the requested test on `192.168.2.226`, with host volume 75%,
440 Hz sine at 6% PCM peak for 20 seconds, and ANC muted. Captured quiet
before (2 s), during playback (4 s), and quiet after (2 s).

**Both microphones now clearly detect 440 Hz**, unlike the previous two
battery checks. The exact physical/power change is not known to the script,
so this result does not establish that the battery itself was the cause.

| Measurement | Reference / left | Error / right |
|---|---:|---:|
| 440 Hz RMS before (FS) | 0.0001354 | 0.0005925 |
| 440 Hz RMS during (FS) | 0.012031 | 0.070101 |
| 440 Hz RMS after (FS) | 0.0001416 | 0.0007386 |
| Tone on/before increase | 38.97 dB | 41.46 dB |
| 60 Hz RMS during (FS) | 0.005108 | 0.001471 |
| Raw ADC clipped samples | 0 | 0 |

440 Hz dominates both channels during playback. 60 Hz remains in both;
the reference quiet-baseline values are 0.005125 and 0.005126 RMS FS, so
the hum persists when the host tone is absent. The error microphone's
quiet spectrum remains dominated near 261 Hz. Measurements use Welch PSD
with 1 Hz bins, 440 ±5 Hz and 60 ±3 Hz bands.

No live faults or record overflow occurred. Playback stopped. Host volume
remains 75%; FPGA audio enable 0, gain 0, mute 1. The ANC sweep remains
cancelled. `results.json`, `reference_check.png`, raw WAVs and `check_ref.py`
provide measurements, plots, evidence and reproduction.
