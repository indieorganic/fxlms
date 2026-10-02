# One-board live ANC and microphone capture test plan

## Recording image compatibility

Use the REC2 combined image and its matching `kr260_anc_tool` for new
captures. This revision uses 256-frame DMA packets, a 4096-frame FIFO,
and a hardware frame limit to avoid scheduler-induced and post-capture
overflows. A new tool reports `record requires REC2` on an older image;
deploy both artifacts together. A nonzero overflow still invalidates the
trial. Do not increase the DMA timeout to hide dropped samples.

## Setup

Use one KR260 with `kr260_axil_dma`, one Pmod I2S2 on PMOD1, and `kr260_anc_tool`. A host computer drives the noise speaker. Two preamplified microphones feed the I2S2 line input: left/tip is the reference near the noise speaker; right/ring is the error mic at the quiet point. The KR260 DAC drives an amplifier and the antinoise speaker. Fix all positions and gains during a trial. See [LAB_GUIDE.md](LAB_GUIDE.md) for wiring and acoustic placement.

The new `live-record` command captures both raw ADC channels while live FxLMS runs. The board's S2MM DMA writes each stereo frame into DDR-backed memory; frame bit 24 marks when ANC was enabled. The command saves `<base>_left.wav`, `<base>_right.wav`, and `<base>_markers.txt`. It records three seconds of ANC-off baseline, `-t` seconds of ANC, then three seconds of ANC-off baseline. `-t` must be 1–24, so the requested capture is at most 30 seconds. This path requires a rebuilt bitstream and on-board tool; older deployed builds do not support it.

Apply the proposed [physical setup and identification gates](LAB_GUIDE.md#9-proposed-acoustic-setup-adjustments-2026-10-01)
before the next test: fixed mounts, reference mic near the noise source, error
mic near the ANC speaker, analog headroom, and a quiet identification interval.
The distances and SNR/repeatability targets there are initial lab targets.
Digital microphone attenuation does not prevent analog/ADC clipping.

For the next 440 Hz trial, follow the [speaker/microphone adjustment order](LAB_GUIDE.md#immediate-speaker-volume-and-microphone-gain-adjustments):
reduce error-mic **analog** gain by about 6 dB initially, leave reference-mic
analog gain unchanged, and hold the host tone at 6% full-scale PCM peak with
unchanged host sink/stream volume. Improve ANC-speaker proximity first;
increase its amplifier level gradually only if the probe remains weak.
Check raw peaks around -12 to -6 dBFS with zero clipping, then reidentify
before running ANC. Do not interpret the estimated 10× path mismatch as a
speaker-volume multiplier.

## Preflight

1. Confirm the new app and tool revisions are deployed. Run `status`, `selftest`, and `clock-check`; require the expected version, `SELFTEST_PASS`, and audio clock lock. Use `scripts/find_uio.sh` to locate the current register and DMA UIO devices. In unattended SSH, use the individual commands with the [RUNBOOK.md](RUNBOOK.md) `sudo -S` pattern.
2. With both amplifiers low, use `monitor -t 10` to check the reference peak and tap each mic separately. Record a short stereo WAV with `record` to verify that the left and right channels are connected correctly and neither clips. `adc_peak_q23` alone measures only the reference channel.
3. Stop the host noise and run identification with explicit gains matching the planned experiment, for example `identify -t 30 -o shat.hex -g 2097152 --ref-gain 0.5 --err-gain 0.5` (append the discovered UIO arguments). Require rising `id_completed`, nonzero DAC probe, zero faults and nonzero coefficients. These checks establish operation, not path accuracy. Repeat identification three times and independently check gain at 300/440 Hz; compare phase only with calibrated timing. Reidentify after changing position, analog gain, or input gain.

## Acoustic trial

1. Play a repeatable host WAV through the **host speaker**, starting with a modest 200–500 Hz tone, then a broader band-limited noise file. Keep host volume and microphone preamp gains fixed. Set the input peak below clipping; roughly −12 to −6 dBFS is a starting target.
2. Start live capture with reduced output gain and the validated identification/gain convention:

   ```bash
   sudo ./kr260_anc_tool live-record -t 12 -s shat.hex -o trial01 -g -2097152 --ref-gain 0.5 --err-gain 0.5 -r /dev/uioREG -u /dev/uioDMA
   ```

   This example repeats the reversed -0.25 output convention of the latest
   experiment with +0.25 identification gain; polarity must be validated for
   the setup. `-g` is signed Q1.23 (`2097152` is +0.25; `8388607` is the
   largest positive value, just below unity). Keep identification/live gain
   ratios explicit, and do not apply the identification gain twice in the
   plant model. The host tone must run throughout the baseline → ANC →
   baseline interval. Stop if antinoise becomes harsh or clips.
3. Verify the two WAV files have equal frame counts, neither channel clips, `wav_record_ovf=0`, and `live_faults=0x0`. Read `anc_first_frame` and `anc_last_frame` from the marker file. Both must lie inside the capture, with nonzero baseline on each side. A missing or fragmented marker invalidates the trial.
4. Repeat at least three times for each stimulus, holding placement and levels fixed. Save the exact noise WAV, tool output, coefficients, capture files, and positions/gains with each trial.

## Analysis

Use equal-length steady windows of the **same** error-mic recording before and during ANC. Exclude the first part of ANC-on while the filter converges and any start/stop transient. Compute `20 log10(RMS_off / RMS_on)` and, for tones, compare energy at the tone frequency. Check the reference channel's RMS and spectrum across both windows; reject a trial if the host source changed or either channel clipped. Compare the first and last ANC-off baselines to detect room or gain drift. Report the windows, raw RMS values, dB reduction, and trial-to-trial spread. Phase 4's digital `ANC_PERFORMANCE` is a separate core regression and is not the acoustic result for this setup.

## Acceptance gates

Before relying on an acoustic measurement, verify the new record-marker packing and FIFO path in RTL simulation; rebuild the combined bitstream; compile `kr260_anc_tool.c` on the KR260; run the existing `selftest`, Phase 4, loopback, WAV play/record regressions; and perform a real 30-second live capture without record overflow, DMA timeout, marker gaps, or ANC faults. Compare the raw channels from `live-record` against the existing `record` command in a stable diagnostic setup. A clean x86 compile or RTL unit test alone does not establish board operation.


The 2026-10-01 440 Hz result is evidence of partial tone cancellation, not a
full acceptance pass: total RMS increased and six raw error samples clipped.
Its [hardware/MATLAB investigation](../results/2026-10-01_154021_440hz_acoustic_anc_rec2/difference_investigation/README.md)
shows why the controller's `shat` must not automatically be treated as the
true physical plant. Additional synchronized DAC/microphone capture remains
a proposed instrumentation improvement.

## Identification with simultaneous raw ADC recording

`kr260_anc_tool identify-record` uses the REC2 capture path while hardware
identification runs. It needs the updated tool compiled on the board; no
bitstream change is required. Example (use discovered UIO nodes):

```bash
sudo ./kr260_anc_tool identify-record -t 20 -o id_capture \
  -g 7549747 --ref-gain 0.5 --err-gain 0.5 -r /dev/uio6 -u /dev/uio5
```

`-t` is 1–24 seconds of identification, with 3 seconds of muted capture before
and after (30 seconds maximum total). Outputs are `id_capture_left.wav`,
`id_capture_right.wav`, `id_capture_shat.hex`, and `id_capture_markers.txt`.
The metadata records frame count, ID progress, DAC peak, and gains. Existing
REC2 hardware markers indicate ANC, not identification, so this command does
**not** claim a sample-accurate digital probe-start marker.

For electrical-reference measurements, connect a suitable line-level DAC
reference to left ADC and retain err_mic on right ADC. Disable host noise.
Both ADC channels are synchronized, but the left recording is then an
electrical reference, not ref_mic. Restore the reference mic before acoustic
ANC testing. The saved shat remains the hardware estimate of the internal
probe-to-scaled-error path; an offline left-ADC-to-right-ADC FIR is a different
transfer function and must not be loaded as its replacement without gain and
converter/timing calibration.

`matlab/analyze_identification_record.m` analyzes three captures named
`id_1` through `id_3`. It selects FIR length/regularization on validation data
and reports prediction accuracy on a separate test interval, alongside
spectral gain, phase, coherence, and the saved hardware shat responses.
