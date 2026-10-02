# Repeated identification, 2026-10-02

Three fresh 30-second identifications were run on REC2 at 192.168.1.138,
with +0.9 output gain and 0.5 reference/error input gains. Host output was
muted throughout the background recording and identification, then restored
to its original unmuted state. No FPGA image or production tool was changed.

All runs had a nonzero DAC probe, zero reported live faults, and 750 saved
coefficients with no clipped taps. Those operational checks did not establish
path accuracy: the estimates failed a provisional 2 dB / 15 degree
repeatability gate at both target frequencies.

| Run | 300 Hz magnitude | Phase | 440 Hz magnitude | Phase |
|---|---:|---:|---:|---:|
| 1 | 0.01777 | -104.51 deg | 0.01517 | +0.94 deg |
| 2 | 0.02086 | +14.41 deg | 0.05436 | +41.01 deg |
| 3 | 0.04920 | +3.07 deg | 0.04647 | +60.92 deg |

These are FIR responses of the effective identified path, including the ID
output and error-input gains. Phase is computed against the coefficient tap
origin; it is not an independent acoustic phase measurement.

The maximum pairwise circular phase differences are 118.92 degrees at 300 Hz
and 59.99 degrees at 440 Hz. Gain ranges are 8.85 and 11.08 dB respectively.
No candidate was promoted or averaged into a recommended shat.

The 3-second background capture measured raw reference RMS -42.41 dBFS and
raw error RMS -38.70 dBFS. These are background levels, not identification
probe SNR: the probe response was not recorded during identification.

## Synchronized measurement remains pending

The current FPGA records raw left/right ADC only. The existing WAV loopback
command enables recording and starts a separate playback thread after a
20 ms software delay; no DAC sample timestamp is captured. An acoustic
cross-correlation cannot separate this unknown launch offset from physical
propagation delay, so it cannot establish calibrated absolute phase.

The user was asked to choose between temporarily supplying a suitable
line-level DAC reference to the left ADC while retaining err_mic on the
right, or retaining the wiring and adding FPGA TX capture support. Do not
connect an amplified speaker output directly to an ADC input. The electrical
reference option also needs its converter/reference-channel delay accounted
for when comparing with a digital-command-to-error shat.

Files: `background_left.wav`, `background_right.wav`, `shat_1.hex` through
`shat_3.hex`, per-stage logs, `session.log`, `metadata.json`, and
`repeatability.json`. Recompute response metrics with:

```bash
python3 assess_identification.py .
```

An earlier attempt in `../2026-10-02_151446_repeated_path_id` exited before
capturing because the record command was supplied a duration instead of its
required frame count. This completed run used 72000 frames.
