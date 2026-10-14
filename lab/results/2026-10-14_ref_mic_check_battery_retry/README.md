# Microphone retest after suspected battery problem

Repeated the user's requested check on `192.168.2.226`: host volume 75%,
440 Hz at 6% PCM peak for 20 seconds, ANC muted. Captured two seconds quiet,
four seconds during playback, and two seconds quiet afterward.

**Neither microphone recovered a clear 440 Hz response.**

| Measurement (RMS FS) | Reference | Error |
|---|---:|---:|
| Quiet-before 440 Hz band | 0.000000869 | 0.000000904 |
| During-playback 440 Hz band | 0.000000610 | 0.000000643 |
| During-playback 60 Hz band | 0.00002805 | 0.00003736 |

The host monitor confirms clean software playback at 0.04244 RMS FS.
Microphone readings remain similar to the preceding unsuccessful battery
test. No ADC clipping or recording/live faults occurred. This does not
establish that the battery itself is defective: verify audible speaker
output and the microphone/preamp power and connections, preferably by
returning to the last working power setup and repeating the check.

Playback stopped; host volume remains 75%. FPGA final state is audio
enable 0, gain 0, mute 1. The ANC sweep remains cancelled.
See `results.json`, `reference_check.png`, raw WAVs and `check_ref.py`.
