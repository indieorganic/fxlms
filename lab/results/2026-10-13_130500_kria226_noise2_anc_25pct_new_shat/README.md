# Synthetic-noise ANC repeat with volume-adjusted SHAT

Board: `kria`, `192.168.2.226`, running `kr260_axil_dma_drain`. This run
used the new unclipped SHAT from
`../2026-10-13_130219_kria226_path_identification_25pct_volume_adjusted/id_1_shat.hex`.
The FPGA output settings stayed at +0.25 for identification and -0.25 for
ANC; reference and error input gains stayed at 0.5. The operator adjusted
the physical speaker volume before the new identification. The host replayed
the same 45-second `host_noise2.wav`: 300, 440, and 600 Hz tones plus
180–1000 Hz Gaussian noise at 6% PCM peak.

After an unclipped 3-second preflight, the board recorded 3 seconds ANC off,
24 seconds ANC on, and 3 seconds ANC off (720000 frames per microphone,
24 kHz, 24-bit). Hardware ANC markers are frames 72003 through 648011.
The run had zero clipped samples, live faults, recording overflow, and
capture drops. The audio clock remained locked; playback completed and
the ANC output was disabled afterward.

MATLAB `analyze_noise.m` compared equal two-second windows before ANC and
near the end of ANC. Positive reduction means lower error-mic level:

| Error-mic metric | Reduction (dB) |
|---|---:|
| Overall AC RMS | -0.027 |
| 300 Hz ±5 Hz | 7.539 |
| 440 Hz ±5 Hz | 2.960 |
| 600 Hz ±5 Hz | 4.803 |
| Non-tone, 20 Hz–Nyquist | -2.713 |

The final ANC-off error AC RMS baseline was 0.111 dB above the initial
baseline. The 300/440/600 Hz bands fell, but total error AC RMS was
essentially unchanged and non-tone noise increased. This run does not show
broadband cancellation. The non-tone metric includes room and device noise
outside the injected band.

The prior noise trial with the earlier 25% SHAT had -1.252 dB overall AC
RMS reduction and -1.352 dB non-tone reduction. Its initial error baseline
was 0.02468 FS versus 0.02430 FS here. The physical speaker volume and SHAT
both changed between runs, so their separate effects cannot be inferred from
the comparison. The microphones were nearly identical in the preceding
host-tone test; wiring and placement remain an interpretation limit.

`analysis.json` and `analysis.png` contain the measurements and plot.
`capture.json`, `markers.txt`, the raw microphone WAVs, `run_trial.py`,
and the command logs provide reproduction details.
