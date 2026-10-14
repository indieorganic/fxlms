# Host volume correction and 440 Hz replay

After the user reported no audible host tone, corrected PulseAudio master
volume from raw value 62 (effectively zero) to **62%**, raw value 40632.
Played a 20-second 440 Hz sine at 6% PCM peak and captured quiet/tone/quiet
microphone recordings with ANC muted. Physical speaker controls were not changed.

The host audio monitor confirms a clean 440 Hz tone at 0.04244 RMS FS.
Neither microphone recording shows the test tone: reference 440 Hz band RMS
is 0.000000630 during playback versus 0.000000713 before; error channel is
similarly near zero. No clipping or transport faults occurred. This capture
also differs substantially from the previous hum-dominated capture; no cause
for that change has been established.

The active host port is **analog-output-headphones** (available); line out
is reported unavailable. Audibility and the physical speaker connection need
confirmation. The monitor signal alone does not prove physical speaker output.

Host volume remains at 62%. Playback has stopped. FPGA final registers:
audio enable 0, gain 0, mute 1. Results, raw WAVs, monitor PCM and plot are
in this directory. `check_ref.py` reproduces the test and explicitly sets 62%.
