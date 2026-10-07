# Repeated path identification — kria139, 2026-10-07

Fresh 20-second hardware pseudorandom-probe identification on 192.168.1.139,
with +50% output gain and 0.5 reference/error digital gains. Host audio was
muted during identification and restored afterward. The directory name comes
from the reused 440 Hz trial preparation script; the identification probe is
not a 440 Hz tone.

ID_RECORD_PASS: 480006 iterations, nonzero DAC probe, zero live faults and
recording overflow. Captured 624000 frames per channel (3 s before, 20 s ID,
3 s after), 24 kHz/24-bit. No raw clipping on either channel. Reference peak
0.03607 FS; error peak 0.94680 FS, leaving limited headroom during probing.
All 750 saved SHAT taps are nonzero. These operational checks do not independently
establish path-model accuracy. No ANC attenuation test was run in this step.

New coefficients: id_1_shat.hex. Raw recordings: id_1_left.wav (ref_mic),
id_1_right.wav (err_mic). Metadata and clipping checks: metadata.json,
id_1_markers.txt, quality.json. Output muted/disabled by normal cleanup.
