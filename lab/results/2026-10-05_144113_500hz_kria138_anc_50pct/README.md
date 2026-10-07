# kria138 500 Hz ANC attempt — 2026-10-05

Latest REC2 image loaded and hash verified on 192.168.1.138. Matching tool
compiled on-device. Selftest, clock check and 513-frame recording passed;
deployment evidence is in `../2026-10-05_143817_kria138_rec2_reload/`.

Fresh identification (+0.5 output, 0.5 reference/error gains) passed with
480001 iterations, zero faults/overflow and zero raw ADC clipping. Evidence:
`../2026-10-05_144017_kria138_500hz_anc_preparation/`.

Host 500 Hz tone used 6% PCM peak, 100% sink/stream volume. Both raw channels
passed the three-second tone preflight without clipping. Live ANC used reversed
-0.5 output gain and 0.5 reference/error gains, with a requested 3-second baseline,
12 seconds ANC, then 3-second baseline.

The live-record command failed with `live_faults=0x4 audio_status=0x1`.
Record overflow was zero and the audio clock remained locked. The post-cleanup
status showed live_faults=0, which does not negate the fault logged during the
trial. The tool rejected the run before writing ANC WAV files, so there is
**no valid attenuation measurement**. Preflight WAVs, SHAT, settings and failure
logs are preserved. Host playback terminated in the script's finally block;
the board command cleanup muted and disabled audio. No further trial was run.
