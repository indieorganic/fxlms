# KR260 single-tone ANC sweep, 200 Hz to 1 kHz

Board: `kria` at `192.168.2.226`, running `kr260_axil_dma_drain`. Used the
unclipped SHAT from
`../2026-10-13_130219_kria226_path_identification_25pct_volume_adjusted/id_1_shat.hex`.
The host analog speaker played each tone separately at 6% PCM peak. The FPGA
ANC output gain was -2097152 Q1.23 (-0.25), and both input gains were 0.5.
The reference microphone had been moved before this sweep; no new path
identification was performed after that move because the speaker/error-mic
path was assumed unchanged.

For each frequency, a 1-second raw-ADC preflight confirmed a visible,
unclipped tone. The board then recorded 3 seconds ANC off, 12 seconds ANC on,
and 3 seconds ANC off, 432000 frames per microphone at 24 kHz, 24-bit.
Each trial used equal two-second windows before ANC and near the end of ANC.
Tone reduction is the ratio of coherent error-mic tone amplitudes; AC RMS
reduction uses the same windows with DC removed. Positive values mean lower
error-mic level during ANC. The post/pre column compares the final and
initial ANC-off tone amplitudes; values far from zero limit attribution of
the before/on change to ANC alone.

| Tone (Hz) | Error tone reduction (dB) | Error AC RMS reduction (dB) | Post/pre off tone (dB) |
|---:|---:|---:|---:|
| 200 | 23.96 | 4.80 | +0.27 |
| 300 | 32.20 | 15.61 | -0.29 |
| 400 | 35.69 | 14.41 | +0.00 |
| 500 | 14.69 | 8.88 | -0.02 |
| 600 | 27.08 | 7.45 | -0.73 |
| 700 | 43.89 | 11.56 | -0.02 |
| 800 | 31.55 | 6.89 | +2.21 |
| 900 | 14.28 | 1.39 | +0.57 |
| 1000 | 18.38 | 4.69 | -1.87 |

All nine captures had zero ADC clipping, live faults, recording overflow,
and capture drops. The 800 Hz and 1 kHz off baselines drifted by more than
1 dB, so their attenuation numbers need extra caution. The 900 Hz trial
had the smallest initial error-mic tone and only 1.39 dB AC RMS reduction.
These separate single-tone results demonstrate cancellation of coherent
tones under this setup; they do not establish broadband-noise cancellation.
Earlier noise-pattern trials did not show broadband improvement.

The host stopped each tone after its capture. After the sweep, no board tool
remained running; the FPGA audio enable was 0 and output mute was asserted.
`tone_sweep.png`, `summary.csv`, and `summary.json` provide the plot and
measurements. The per-tone `*_left.wav`, `*_right.wav`, `*_markers.txt`,
preflight WAVs, status logs, and `run_sweep.py` provide reproduction evidence.
