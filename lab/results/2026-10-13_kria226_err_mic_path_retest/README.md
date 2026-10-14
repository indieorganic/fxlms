# KR260 error-mic secondary-path retest after power cycle

Board `192.168.2.226`, `kr260_axil_dma_drain`, 24 kHz. UIO names were
discovered from sysfs: `/dev/uio5` is `kr260_axil_regs`, `/dev/uio4`
is `dma`, and `/dev/uio6` is `fabric`. This corrected the stale UIO
arguments used in the preceding failed status attempts. `u-dma-buf` was
loaded at 4 MiB. An initial 1-second recording failed at DMA frame 0 after
the power cycle; unloading and reloading the same FPGA app cleared it. The
subsequent 1-second recording and full test passed.

## Independent speaker probe

Host noise was not intentionally played. With ANC off, `wav-loopback`
played eight separate 1-second stereo tones at 0.0625 PCM full-scale peak,
with 1 second of silence at each end. The KR260 DAC drove the antinoise
speaker. Synchronized raw ADC recordings are `speaker_path_left.wav`
(reference mic) and `speaker_path_right.wav` (error mic). The saved input
is `speaker_probe.wav`. The WAV path bypasses the ANC output-gain register.

The error-mic peak was 0.9073 full scale, with **zero clipped samples**;
the reference-mic peak was 0.1202 full scale. During the tones, the
error-mic amplitude was 11.2–53.9 times the reference-mic amplitude,
depending on frequency. This differs sharply from the nearly identical
channels in the earlier host-speaker and ID captures. It shows that the
current ADC channels respond differently to the KR260 speaker, although a
physical one-mic-at-a-time wiring check is still needed to prove microphone
identity and placement.

## Three hardware identifications

Three consecutive 20-second `identify-record` captures used output gain
0.25 and reference/error input gains 0.5. Each completed 480007 ID
iterations with a nonzero DAC probe, zero live faults, and zero recording
overflow. No raw channel clipped. Error-mic peaks were 0.6040, 0.6098, and
0.6295 full scale. Pairwise correlation of the 750-tap `shat` vectors was
0.99953–0.99958.

For comparison, the raw error-mic tone amplitude was divided by the known
0.0625 playback amplitude, then multiplied by the ID output gain 0.25 and
error input gain 0.5. This gives the magnitude convention of the saved
`shat` response. The speaker probe and median hardware `shat` differed
by at most **0.22 dB** across the eight tested frequencies:

| Hz | Measured effective gain | Median `shat` magnitude | Measured / `shat` (dB) |
|---:|---:|---:|---:|
| 200 | 1.706 | 1.699 | +0.03 |
| 300 | 1.398 | 1.434 | -0.22 |
| 440 | 1.080 | 1.084 | -0.03 |
| 500 | 1.036 | 1.037 | -0.00 |
| 600 | 0.981 | 0.973 | +0.06 |
| 700 | 0.949 | 0.965 | -0.14 |
| 800 | 0.962 | 0.942 | +0.18 |
| 1000 | 0.868 | 0.858 | +0.10 |

The error-mic tone was at least 60 dB above the same-frequency amplitude in
the initial silence window. These are **magnitude-only** comparisons. The
WAV input and raw ADC capture were not calibrated to a common sample origin,
so phase and absolute path delay have not been validated. The 0.907 peak
leaves little headroom for any louder probe; reduce playback amplitude
before increasing speaker or microphone gain. This configuration differs
from the October 1 setup, so this result does not explain that earlier
path-gain mismatch.

`analysis.json` and `path_magnitude_comparison.png` contain the full
measurements. `run_probe.py`, `analyze.py`, WAVs, coefficients, markers,
metadata, and command logs reproduce the test. The final board status had a
locked audio clock, zero live faults, recording overflow, and capture drops.
