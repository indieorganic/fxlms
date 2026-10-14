# Synthetic-noise ANC trial on kria226

Board: `kria` at `192.168.2.226`, running `kr260_axil_dma_drain`. Used the
unclipped 25% output-gain identification from
`../2026-10-13_125044_kria226_path_identification_25pct/id_1_shat.hex`.
The ANC output gain was -2097152 Q1.23 (-0.25), with reference and error
input gains of 0.5. The host played the saved 45-second `host_noise2.wav`:
300, 440, and 600 Hz tones plus 180–1000 Hz Gaussian noise at 6% PCM peak.

After an unclipped 3-second microphone preflight, the board recorded
3 seconds ANC off, 24 seconds ANC on, and 3 seconds ANC off. Both raw ADC
channels have 720000 frames at 24 kHz, 24-bit. The hardware ANC markers are
frames 72003 through 648010. Playback completed, and the ANC output was
disabled afterward. No ADC clipping, live faults, recording overflow, or
capture drops occurred; the audio clock remained locked.

MATLAB `analyze_noise.m` compared equal two-second windows before ANC and
near the end of ANC. Positive reduction means the error-mic level fell:

| Error-mic metric | Reduction (dB) |
|---|---:|
| Overall AC RMS | -1.252 |
| 300 Hz ±5 Hz | 6.830 |
| 440 Hz ±5 Hz | 5.846 |
| 600 Hz ±5 Hz | 0.072 |
| Non-tone, 20 Hz–Nyquist | -1.352 |

The final ANC-off baseline changed -0.088 dB from the initial baseline.
This run reduced the 300 and 440 Hz bands but increased total error-mic AC
RMS by 1.252 dB and the measured non-tone level by 1.352 dB. It did not
demonstrate broadband cancellation. The non-tone metric includes room and
device noise outside the injected band. The microphone channels were nearly
identical in the preceding 440 Hz host-speaker test, so check their physical
placement and wiring before interpreting this as a two-point acoustic result.

`analysis.json` and `analysis.png` contain the measurements and plot;
`capture.json`, `markers.txt`, `ref_mic.wav`, `err_mic.wav`, `run_trial.py`,
and the logs provide the capture evidence and reproduction details.
