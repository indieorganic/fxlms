# Synchronized electrical-reference / error-mic measurement

2026-10-02, board 192.168.1.138, existing REC2 firmware. User connected a
line-level DAC reference to the left ADC; the right ADC remained err_mic.
The left channel is therefore not ref_mic in these recordings.

Host output was muted during the measurements and restored afterward.
Three probes played identical left/right 24 kHz, 24-bit DAC data: silence,
a 300 Hz burst at 1–4 s, silence, a 440 Hz burst at 5–8 s, then silence.
Both bursts used 6% full-scale peak and 50 ms fades. Both ADC channels were
captured together. Analysis uses 1.5–3.5 s and 5.5–7.5 s of each capture.
No acoustic-onset shifting is performed: phase is arg(err ADC / line ADC)
with both phasors calculated on the same sample indices.

## Physical path is repeatable

| Frequency | Median err/line ADC gain | Median relative phase | Gain range across runs | Phase range |
|---|---:|---:|---:|---:|
| 300 Hz | 0.33644 | +151.68 degrees | 0.059 dB | 0.485 degrees |
| 440 Hz | 0.15438 | +149.09 degrees | 0.149 dB | 0.668 degrees |

These gains are ADC amplitude ratios, including the different electrical
reference and microphone front-end gains. They are not pressure-per-volt
calibrations. The absolute digital-command-to-error phase additionally
requires calibration of the electrical-reference ADC/converter delay.
Do not compare this relative phase directly with a shat tap-origin phase.

From the known 6% DAC amplitude, the measured digital-DAC-to-raw-error
magnitude is approximately 0.409 at 300 Hz and 0.204 at 440 Hz. At the
identification settings (+0.9 DAC gain, 0.5 error input gain), expected
effective magnitudes are approximately **0.184** and **0.092**.

No ADC samples clipped. Record overflow and live faults remained zero.
All WAV probes reported sticky playback underflow; its timing is not logged.
Within each analyzed two-second interval, the electrical reference phase
range across eight quarter-second windows was at most 0.026 degrees at
300 Hz and 0.011 degrees at 440 Hz, supporting stable steady-state playback
in those windows. This is not a claim that the complete playback was fault-free.

## Repeated identification remains unreliable

After probing, three independent 30-second identifications used +0.9 output
gain and 0.5 input gains. All completed with nonzero DAC output, zero live
faults, and 750 non-clipped shat taps.

| Run | 300 Hz shat magnitude | Phase | 440 Hz shat magnitude | Phase |
|---|---:|---:|---:|---:|
| 1 | 0.04695 | +19.14 degrees | 0.09092 | +44.18 degrees |
| 2 | 0.01649 | +40.31 degrees | 0.03572 | +50.88 degrees |
| 3 | 0.02705 | +67.35 degrees | 0.05293 | +33.27 degrees |

Identification magnitude ranges are 9.09 dB at 300 Hz and 8.12 dB at
440 Hz; phase spreads are 48.22 and 17.61 degrees. Both fail the provisional
2 dB / 15 degree repeatability gate. At 300 Hz all estimates substantially
underestimate the independently measured effective magnitude. One 440 Hz
estimate agrees in magnitude, but the set is not repeatable.

No new shat was selected or promoted. Averaging three inconsistent FIRs is
not sufficient validation of a replacement. No ANC run was performed with
the electrical-reference connection substituted for the normal reference mic.

## Interpretation and next diagnostic

The measured physical response is highly repeatable while the identification
results vary widely. This points toward identification quality or its signal
alignment/model assumptions, rather than large physical path movement during
the probe tests. It does not distinguish inadequate identification SNR,
convergence problems, or an ID/live timing mismatch. Background error RMS was
-37.17 dBFS; the identification probe response was not captured, so its SNR
has not been measured.

Next, capture both channels during the actual broadband identification probe
and calibrate the digital-command-to-electrical-reference delay. That allows
offline FIR estimation and validation against held-out data, and comparison
with hardware shat in the same delay/gain convention. Two narrowband tones
alone cannot determine a validated 750-tap full-band replacement.

## Artifacts

- `probe_1.wav` through `probe_3.wav`: transmitted stereo probes.
- `probe_N_left.wav`: electrical reference; `probe_N_right.wav`: err_mic.
- `background_left.wav`, `background_right.wav`: source-silent capture.
- `shat_1.hex` through `shat_3.hex`: repeated identification outputs.
- `synchronized_response.json`, `repeatability.json`: measured responses.
- `run_probe.py`, `analyze_probe.py`, `assess_identification.py`: reproduction.
- `session.log`, per-stage logs, `metadata.json`: settings and status evidence.

Recompute metrics from this directory with:

```bash
python3 analyze_probe.py .
python3 assess_identification.py .
```

The earlier `../2026-10-02_152154_synchronized_path_probe` attempt stopped
before playback because the remote output directory was root-owned and
rejected probe upload. This completed attempt corrected directory ownership.
