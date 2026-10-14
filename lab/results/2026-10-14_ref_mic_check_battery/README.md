# Microphone retest after user switched to battery power

Repeated the quiet–440 Hz–quiet test on KR260 `192.168.2.226` with ANC
muted. Host master volume remained 75%; the same 6%-peak 440 Hz PCM tone
played for 20 seconds. Raw captures are two seconds quiet before, four
seconds during playback, and two seconds quiet after. The exact device
changed to battery power has not yet been confirmed.

| Measurement | Reference | Error |
|---|---:|---:|
| Previous quiet 60 Hz RMS (FS) | 0.011725 | 0.001840 |
| Battery quiet 60 Hz RMS (FS) | 0.00003080 | 0.00003961 |
| 60 Hz reduction | 51.61 dB | 33.34 dB |
| Previous playback 440 Hz RMS (FS) | 0.025535 | 0.034894 |
| Battery playback 440 Hz RMS (FS) | 0.000000646 | 0.000000650 |
| 440 Hz signal drop | 91.94 dB | 94.60 dB |

Quiet 60 Hz values combine the before/after band powers and take their RMS.
Bands use Welch PSD, 1 Hz bins: 60 ±3 Hz and 440 ±5 Hz. The comparison is
against `../2026-10-14_ref_mic_check_volume75/`.

**The hum dropped, but the useful test tone disappeared from both microphone
channels. This does not verify a successful hum fix.** Check which device
changed power and confirm its power, connections and speaker audibility.
The host audio monitor still recorded a clean 440 Hz tone at 0.04244 RMS FS;
this confirms software playback, not physical speaker emission.

No ADC clipping or transport faults were reported. Host playback stopped;
FPGA audio enable 0, output gain 0, mute 1. Host volume remains 75%.
The ANC sweep remains cancelled.

`results.json` and raw WAVs contain the test evidence. `power_comparison.json`
and `power_comparison.png` compare power configurations; `reference_check.png`
compares quiet/playback within this run. `check_ref.py` reproduces the test.
