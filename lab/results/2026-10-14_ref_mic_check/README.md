# Reference microphone check — 440 Hz, ANC off

The three-core ANC sweep was cancelled at the user's request. This test used
KR260 `192.168.2.226`, recording raw left/reference and right/error channels
at 24 kHz, 24-bit: 2 seconds quiet, 4 seconds during a host 440 Hz tone,
then 2 seconds quiet. Host WAV peak was 6% full scale. The physical speaker
controls, host sink volume, and FPGA design were unchanged.

## Result

**The reference microphone did not show a convincing response to the host
tone. The acoustic host-to-reference path is not yet verified.**

| Measurement | Quiet before | Tone playing | Quiet after |
|---|---:|---:|---:|
| Reference 440 Hz band RMS (FS) | 0.000318 | 0.000351 | 0.000465 |
| Reference 60 Hz band RMS (FS) | 0.012283 | 0.012326 | 0.012260 |
| Reference total AC RMS (FS) | 0.016508 | 0.014883 | 0.014499 |
| Error 440 Hz band RMS (FS) | 0.000736 | 0.000654 | 0.000979 |

The reference 440 Hz band rose only 0.85 dB relative to the initial quiet
capture, and its final quiet level was higher still. Its dominant component
was 60 Hz in all three captures. No ADC clipping was found. Tone-band RMS
integrates Welch PSD over 440 ±5 Hz; the hum band uses 60 ±3 Hz, with 1 Hz
frequency bins. Small changes in these noise bands are not proof of a
received coherent tone.

The host PulseAudio monitor recorded a clean 440 Hz signal at 0.04244 RMS
and 0.06003 peak. This confirms generation and routing into the host sink,
not an audible signal at the physical speaker. The sink's master volume
remained **62/65536 (displayed 0%, -181.45 dB)** before, during and after
playback, with mute off. Its extremely low setting is an immediate issue
to resolve before diagnosing the microphone as faulty. The 60 Hz component
is measured, but its physical/electrical origin has not been established.

Next: restore an intended audible host speaker level, repeat this on/off
measurement, then investigate reference microphone wiring/grounding if the
tone is still absent or the 60 Hz component remains dominant. No ANC sweep
should be interpreted until the reference stimulus is verified.

## Final state and files

No previous sweep process or board ANC tool was running at the start.
The FPGA ended with audio enable 0, output gain 0 and mute asserted.
The test's `paplay` and `parec` processes were stopped.

- `check_ref.py`: repeatable test and analysis script (network/audio access required).
- `results.json`: numerical measurements and host/FPGA control states.
- `reference_check.png`: spectra and waveforms.
- `quiet_*_left/right.wav`, `tone_440hz_left/right.wav`: raw microphone captures.
- `host_440hz.wav`: generated test stimulus.
- `host_monitor.pcm`: stereo signed 16-bit little-endian host monitor, 24 kHz.
- `*_status.txt`, `controls_*.txt`, `sink_inputs_during.txt`: transport/audio evidence.

Run `/usr/bin/python3 check_ref.py` from a copy of this result directory for
a repeat, preserving the previous measurements separately.
