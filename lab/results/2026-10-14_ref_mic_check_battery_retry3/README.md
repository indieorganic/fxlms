# Repeat microphone check at 75% host volume

Repeated on KR260 `192.168.2.226`: 440 Hz, 6% PCM peak, 20-second playback,
ANC muted. Raw capture: 2 s quiet before, 4 s during tone, 2 s quiet after.
No physical power configuration change was reported for this repeat.

Both microphones clearly detected 440 Hz. No clipping or live/record faults
occurred. Quiet 60 Hz values below combine before/after band powers.
Comparison is against `../2026-10-14_ref_mic_check_battery_retry2/`.

| Channel | 440 Hz RMS during (FS) | Quiet 60 Hz RMS (FS) | Hum change vs last run |
|---|---:|---:|---:|
| Reference | 0.026628 | 0.010607 | +6.32 dB |
| Error | 0.040988 | 0.001940 | +2.30 dB |

The reference hum has increased again, so the earlier lower-hum result is
not stable across these setup changes/repeats. The recordings alone do not
identify the physical cause. Measurements integrate Welch PSD in 440 ±5 Hz
and 60 ±3 Hz bands, with 1 Hz bins.

Playback stopped. Host volume remains 75%. FPGA audio enable 0, gain 0,
mute 1. ANC sweep remains cancelled. Evidence: `results.json`,
`reference_check.png`, raw WAVs and `check_ref.py`.
