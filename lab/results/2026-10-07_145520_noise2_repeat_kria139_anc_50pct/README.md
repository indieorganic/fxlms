# Repeated synthetic noise 2 ANC — 2026-10-07

kria139 / 192.168.1.139, corrected drain image, -50% output and 0.5 input gains.
Same host WAV as previous trial (byte equality checked): 300/440/600 Hz tones
plus 180–1000 Hz Gaussian noise at 6% PCM peak. Same SHAT from
`../2026-10-07_144857_kria139_440hz_anc_50pct_preparation/`.
30-second raw capture: 3 off / 24 on / 3 off. Exact markers, metrics and
analysis windows saved in capture.json and analysis.json.

| Reduction | Previous run | This repeat |
|---|---:|---:|
| Error AC RMS | 5.20 dB | 2.68 dB |
| 300 Hz band | 18.34 dB | 22.19 dB |
| 440 Hz band | 6.81 dB | 8.06 dB |
| 600 Hz band | 9.02 dB | 5.51 dB |

Non-tone energy (20 Hz–12 kHz excluding +/-5 Hz tone bands) increased 2.59 dB.
Final baseline error AC RMS was 0.55 dB below the initial baseline.
Between-run initial error AC RMS difference: +0.94 dB.
Reference AC RMS on/off change: -0.11 dB.
Thus identical commanded settings did not give identical acoustic behavior;
the cause of the difference was not established by this repeat.
No raw clipping, live faults, recording overflow or capture drops. Playback
finished; ANC output muted/disabled. Raw files: ref_mic.wav and err_mic.wav;
plots: analysis.png. No commit made.
