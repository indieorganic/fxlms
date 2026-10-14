# 440 Hz reference-microphone check at 75% host volume

At the user's request, raised host master volume from 62% to 75% and played
the same 440 Hz, 6%-peak PCM tone for 20 seconds. ANC remained muted.
Recorded both raw ADC channels: two seconds quiet, four seconds during
playback, two seconds quiet after playback. Board: `192.168.2.226`.

**Both microphones clearly detected the tone.**

| Channel | 440 Hz RMS before (FS) | During (FS) | After (FS) | On/before increase |
|---|---:|---:|---:|---:|
| Reference / left | 0.002030 | 0.025535 | 0.002261 | 21.99 dB |
| Error / right | 0.001795 | 0.034894 | 0.001884 | 25.77 dB |

440 Hz was the dominant spectral component in both channels during playback.
Neither channel clipped; no live faults or recording overflow occurred.
The reference retains a 60 Hz component (0.01121 RMS FS during playback).
The change from the previous nearly quiet captures is larger than can be
attributed solely to the 4.96 dB master-volume increase; any concurrent
physical setup changes were not observed by the test script.

The host-to-reference signal path is verified for this 440 Hz test. This
does not establish microphone calibration, broadband coherence, or ANC
performance. The cancelled ANC sweep was not resumed.

Playback stopped after 20 seconds. Host volume remains 75%; FPGA audio
enable is 0, output gain 0, mute 1. `results.json`, `reference_check.png`,
raw WAV files, status logs and `check_ref.py` provide evidence/reproduction.
