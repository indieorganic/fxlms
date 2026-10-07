# Repeat 440 Hz ANC test — 2026-10-07

Board 192.168.1.138, corrected drain image. Same saved path estimate from
`../2026-10-07_140432_kria138_440hz_anc_75pct_preparation/` and commanded settings:
440 Hz host tone, 6% PCM peak, ANC output -0.75, both input gains 0.5.
Capture: 3 seconds off, 12 seconds on, 3 seconds off; 24 kHz/24-bit.

Error-mic tone reduction: **3.45 dB** versus initial baseline (prior trial
3.04 dB). Overall RMS reduction: 4.11 dB. Final off-baseline tone was 0.89 dB
below the initial baseline, giving 2.56 dB reduction relative to final baseline.
No clipped samples in either channel; zero live faults, recording overflow or
capture drops. Playback finished and ANC output was muted/disabled.

The initial error tone level was 6.34 dB different from the preceding
trial despite identical commanded parameters; treat cross-trial comparisons
accordingly. Reference tone also fell by 3.45 dB, so independent microphone
wiring/placement remains unverified. Exact windows and values: summary.json.
Raw WAVs: ref_mic.wav (left), err_mic.wav (right).
