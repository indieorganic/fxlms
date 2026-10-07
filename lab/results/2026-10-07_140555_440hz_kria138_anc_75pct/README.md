# 440 Hz ANC at 75% output — 2026-10-07

Board 192.168.1.138, corrected drain image/tool. Fresh identification at +0.75
output and 0.5 input gains passed without faults/overflow; the identification
error capture passed the no-clipping gate. Path source:
`../2026-10-07_140432_kria138_440hz_anc_75pct_preparation/`.

Host tone 440 Hz, 6% full-scale PCM peak, unity playback stream volume.
Actual sink settings are saved in host_sink.txt. Live output gain -0.75,
reference/error digital gains 0.5. Capture: 3 s off / 12 s on / 3 s off,
24 kHz, 24-bit, 432000 stereo frames. Raw ADC channels saved separately as
ref_mic.wav (left) and err_mic.wav (right).

Error-channel tone reduction: **3.04 dB**, initial baseline versus late ANC-on.
Final off baseline was 0.45 dB below the initial baseline; reduction relative
to that final baseline is 2.59 dB. Total RMS reduction was 5.37 dB, while
mean-removed RMS reduction was 2.87 dB;
the difference includes DC offset drift. Neither channel clipped; no live
faults, record overflow or capture drops occurred. Playback finished and
board cleanup muted/disabled speaker output.

Channel independence remains unverified: full-record left/right correlation
is 0.99870915, and the reference tone fell by the same 3.04 dB as the error
tone. These may be duplicated/mixed inputs or strongly coupled microphones;
separate microphone wiring/placement should be checked before treating this
as a verified independent-reference ANC measurement. This is one trial.
