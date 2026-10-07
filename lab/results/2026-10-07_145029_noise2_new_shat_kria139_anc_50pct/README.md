# Repeat synthetic noise 2 with fresh SHAT — 2026-10-07

kria139 (192.168.1.139), corrected drain image, ANC output -50%, both input
gains 0.5. Host WAV is byte-identical to the preceding noise2 trial: 300/440/600 Hz
tones plus Gaussian noise limited to 180–1000 Hz, 6% peak. New SHAT source:
`../2026-10-07_144857_kria139_440hz_anc_50pct_preparation/`.
Capture: 3 seconds off / 24 seconds on / 3 seconds off; raw stereo channels
saved as ref_mic.wav and err_mic.wav. MATLAB uses equal two-second windows and
+/-5 Hz Hann-PSD tone bands. Exact windows/metrics are in analysis.json.

| Reduction | Previous SHAT | Fresh SHAT |
|---|---:|---:|
| Error AC RMS | 5.28 dB | 5.20 dB |
| 300 Hz | 27.01 dB | 18.34 dB |
| 440 Hz | 7.89 dB | 6.81 dB |
| 600 Hz | 8.53 dB | 9.02 dB |

Non-tone energy (20 Hz–12 kHz, excluding tone bands) increased 1.62 dB.
Final off-baseline error AC RMS was 0.61 dB below the initial baseline.
Initial error AC RMS differed by +1.86 dB from the previous run despite
identical host PCM and commanded gains. This single run does not establish a
causal SHAT improvement/degradation; overall attenuation is essentially the same.
No clipping, live faults, recording overflow or capture drops occurred.
Playback finished and board cleanup muted/disabled ANC output.
