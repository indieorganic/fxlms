# Speaker and microphone level calibration — 2026-11-21 (ANC3)

The same bounded procedure as `../2026-11-17_setup_calibration/`, run on
192.168.2.226 with the **ANC3** image (`kr260_anc3`, version `0x414e4333`).
The registers were on `/dev/uio5` and DMA on `/dev/uio4`. Adaptive ANC stayed off.
Before this run the board had rebooted into `kr260_axil_dma_drain`. ANC3 was reloaded
with `xmutil`, then selftest and clock-check passed.

Changes from the 11-17 scripts:
- the ANC3 tool path (`/home/ubuntu/kr260_anc3/test/kr260_anc_tool`), the
  ANC3 version checks (including `guard_capture.py`) and the remote directory.
- **The stop rule now uses settled peaks.** The first run (`run1_transient_stop/`,
  complete and valid but kept only as a diagnostic) stopped after the first
  ANC-speaker probe. The reason was the error mic's startup transient, which now
  reaches about 0.47–0.51 FS within the first 0.5 s of *every* capture, quiet ones
  included. That exceeded the 0.5 FS whole-capture threshold. The stop
  rule now uses the settled window (first second excluded), which the
  report already used. The hard checks on the whole capture (no clipped samples,
  peak < 0.8 FS) and the external DAC guard (58982 Q23) are unchanged.

## Results (settled AC RMS / peak, % FS; first second excluded, identification uses 4–10 s)

| Capture | Reference | Error |
|---|---:|---:|
| quiet_before | 1.060 / 2.72 | 0.403 / 2.30 |
| host_tone_30 | 1.095 / 3.07 | 0.464 / 2.74 |
| host_tone_40 | 1.219 / 3.57 | 0.607 / 2.92 |
| host_tone_50 | 1.586 / 4.40 | 0.964 / 3.53 |
| host_noise (50%) | 1.365 / 5.34 | 1.038 / 4.98 |
| anc_speaker_32768 | 1.061 / 2.47 | 0.947 / 4.56 |
| anc_speaker_65536 | 1.063 / 2.55 | 1.755 / 7.14 |
| anc_speaker_131072 | 1.064 / 2.65 | 3.438 / 14.18 |
| quiet_after | 1.075 / 2.92 | 0.484 / 2.93 |

No clipped samples, no guard trips (DAC peaks 4096/8192/16384 Q23), and
`live_faults=0x0` after every capture. Host master stayed at 50% throughout,
verified while streams were open (it was 45% before the run).

## Interpretation

- **The acoustic geometry has changed since 11-17.** At 50% master the 440 Hz
  tone now reaches the error mic **2.70 dB weaker** than the reference mic
  (11-17: 4.28 dB *stronger*). With err-gain 0.5 the scaled error tone is
  about 8.7 dB below the reference; with err-gain 1.0 it would be about 2.7 dB below.
  The 0.5 error gain was chosen for the old geometry, so it should be revisited.
  It has not been changed here.
- The quiet error-channel RMS is lower (0.40% versus 0.78%), and the 440 Hz tone at 50%
  is 31 dB above quiet on the error mic and 42 dB above quiet on the reference mic.
- The ANC speaker raises the error-mic RMS by about 5–6 dB per doubling of the probe
  gain (linear), with no measurable effect on the reference mic (≤0.3 dB).
- The highest settled peak is 14% FS, so there is ample headroom. No change to the
  hardware mic gain or speaker amplifier is indicated at these levels.
- The level checks don't establish ANC attenuation or the secondary-path accuracy;
  the saved SHAT files are diagnostic only.

## Final state

Output gain 0, mute 1 (registers 0x10/0x14). CW_MODE (0x68) reads **2**
(FxLMS); `final_controls` in `results.json` logs audio-enable (offset 8), not mode.
Input gains after the run were reference 1.0 / error 0.5 (152/156 = 65536/32768).
The error gain was then set to **0.75** (0x9C = 49152) at the user's request. This
is between the old 0.5 and the 1.0 that would roughly equalize the two mics. It is
not yet validated by a capture; pass `--err-gain 0.75` explicitly, because tool
defaults may overwrite the register. Host playback is stopped and the host master is 50%.
`calibrate.py`/`analyze.py` reproduce the run (system Python with `LD_LIBRARY_PATH`
and the OpenSSL overrides cleared). Not committed.
