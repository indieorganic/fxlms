# Replacement speaker delay at 50% DAC peak

The replacement speaker now has a strong, **sub-millisecond** measured
response relative to the electrical-reference ADC, much shorter than the
previous speaker's approximately 72.1 ms.

The probe was a 200–3000 Hz linear swept sine lasting 7 seconds, with 1 second
silence before and after and 50 ms fades. Peak digital amplitude was 0.5;
both DAC channels carried the same signal. Left ADC recorded the DAC line
reference; right ADC recorded err_mic. Host playback was muted during capture
and restored afterward. Existing REC2 WAV loopback was used on 192.168.1.138.

## Timing result and clipping limit

- Full-record dominant correlation lobe: 10 samples / **0.417 ms**, normalized
  correlation -0.680.
- Independent **unclipped 6–8 s portion**: 5 samples / **0.208 ms**, normalized
  correlation +0.987; zero clipped error samples in that portion.
- Electrical-reference peak: 0.719 full scale, zero clipped samples.
- Error channel: 22087 clipped samples over the complete recording.

The two estimates use different frequency content; the full-record result
also includes nonlinear clipping. They locate dominant band-limited response
lobes, not an exact frequency-independent propagation onset. The defensible
conclusion is a short approximately 0.2–0.4 ms response rather than the old
72 ms delay, not a precisely calibrated broadband delay value.

The script stopped after the first capture when clipping was detected, so
the planned repeat captures were not run. This recording is not suitable
for a linear shat gain estimate. The exploratory frequency-response values
in `delay_report.json` must not be accepted as calibrated gain/phase because
the lower-frequency part of the sweep clipped heavily.

No live faults or record overflow were reported. The usual sticky WAV
playback-underflow flag was set; simultaneous recording of the actual
electrical reference avoids relying on software playback launch time, but
this is not a fault-free full-playback acceptance test.

The dominant delay now fits well inside the 750-tap / 31.25 ms hardware
window. Reduce the analog error-mic gain (or probe amplitude for subsequent
identification) and obtain unclipped repeated captures before generating a
replacement shat. Digital input gain cannot undo clipping already present
in the raw ADC samples.

## Files and reproduction

`probe_1.wav` is the transmitted stereo probe; `probe_1_left.wav` is the
electrical reference and `probe_1_right.wav` is err_mic. `session.log` records
the clipping-triggered stop. `delay_report.json` and `delay_1.png` contain
MATLAB results. The capture script is `run_probe.py`.

```matlab
addpath('/data/github/fxlms/matlab');
analyze_synchronized_sweep_delay('/data/github/fxlms/lab/results/2026-10-02_161841_new_speaker_chirp_50pct');
```

This supersedes the inconclusive low-level attempt in
`../2026-10-02_160135_new_speaker_delay/`, during which the user reported that
the speaker was silent.
