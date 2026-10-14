# Synthetic-noise ANC after moving the reference microphone

Board: `kria`, `192.168.2.226`, running `kr260_axil_dma_drain`. The operator
moved `ref_mic` before this run. The test reused the unclipped SHAT from
`../2026-10-13_130219_kria226_path_identification_25pct_volume_adjusted`.
FPGA output gain remained -2097152 Q1.23 (-0.25), with reference and error
input gains of 0.5. The host played the same 45-second `host_noise2.wav`:
300, 440, and 600 Hz tones plus 180–1000 Hz Gaussian noise at 6% PCM peak.

The 3-second preflight passed the signal and clipping checks. The board then
recorded 3 seconds ANC off, 24 seconds ANC on, and 3 seconds ANC off:
720000 raw 24 kHz, 24-bit frames per microphone. Hardware ANC markers are
frames 72003 through 648010. Playback completed and ANC output was disabled.
There were zero clipped samples, live faults, recording overflow, or capture
drops; the audio clock stayed locked.

MATLAB `analyze_noise.m` compared equal two-second windows before ANC and
near the end of ANC. Positive reduction means lower error-mic level:

| Error-mic metric | Reduction (dB) |
|---|---:|
| Overall AC RMS | -0.508 |
| 300 Hz ±5 Hz | 6.812 |
| 440 Hz ±5 Hz | 4.809 |
| 600 Hz ±5 Hz | -0.254 |
| Non-tone, 20 Hz–Nyquist | -2.852 |

The final ANC-off baseline was 0.114 dB above the initial baseline. ANC
reduced the 300 and 440 Hz bands but increased overall error AC RMS by
0.508 dB and non-tone noise by 2.852 dB. This run does not demonstrate
broadband cancellation. The non-tone metric includes room/device noise
outside the injected band.

In the preceding trial with the same SHAT, overall reduction was -0.027 dB,
and the initial error AC RMS was 0.02430 FS versus 0.02003 FS here. A
one-second preflight window still shows near-identical left/right waveforms:
correlation 0.9999915 after moving `ref_mic`, versus 0.9999940 before.
This similarity limits attribution of the change to microphone position;
check the channel wiring and placement before drawing acoustic conclusions.

`analysis.json` and `analysis.png` contain the measurements and plot.
`capture.json`, `markers.txt`, raw microphone WAVs, `run_trial.py`, and
command logs provide reproduction details.
