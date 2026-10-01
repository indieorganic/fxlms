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

## Preflight

1. Confirm the new app and tool revisions are deployed. Run `status`, `selftest`, and `clock-check`; require the expected version, `SELFTEST_PASS`, and audio clock lock. Use `scripts/find_uio.sh` to locate the current register and DMA UIO devices. In unattended SSH, use the individual commands with the [RUNBOOK.md](RUNBOOK.md) `sudo -S` pattern.
2. With both amplifiers low, use `monitor -t 10` to check the reference peak and tap each mic separately. Record a short stereo WAV with `record` to verify that the left and right channels are connected correctly and neither clips. `adc_peak_q23` alone measures only the reference channel.
3. Stop the host noise. Run `identify -t 30 -o shat.hex` in a quiet room. Confirm `id_completed` rises and the coefficient file exists. Repeat identification after moving a mic or speaker or changing the antinoise amplifier gain.

## Acoustic trial

1. Play a repeatable host WAV through the **host speaker**, starting with a modest 200–500 Hz tone, then a broader band-limited noise file. Keep host volume and microphone preamp gains fixed. Set the input peak below clipping; roughly −12 to −6 dBFS is a starting target.
2. Start the live capture with reduced output gain first, then increase cautiously if output is clean:

   ```bash
   sudo ./kr260_anc_tool live-record -t 20 -s shat.hex -o trial01 -g 1000000 -r /dev/uioREG -u /dev/uioDMA
   ```

   `-g` is Q1.23; 8388608 is unity. The command must keep the host noise running for the entire baseline → ANC → baseline interval. Stop if antinoise becomes harsh or clips.
3. Verify the two WAV files have equal frame counts, neither channel clips, `wav_record_ovf=0`, and `live_faults=0x0`. Read `anc_first_frame` and `anc_last_frame` from the marker file. Both must lie inside the capture, with nonzero baseline on each side. A missing or fragmented marker invalidates the trial.
4. Repeat at least three times for each stimulus, holding placement and levels fixed. Save the exact noise WAV, tool output, coefficients, capture files, and positions/gains with each trial.

## Analysis

Use equal-length steady windows of the **same** error-mic recording before and during ANC. Exclude the first part of ANC-on while the filter converges and any start/stop transient. Compute `20 log10(RMS_off / RMS_on)` and, for tones, compare energy at the tone frequency. Check the reference channel's RMS and spectrum across both windows; reject a trial if the host source changed or either channel clipped. Compare the first and last ANC-off baselines to detect room or gain drift. Report the windows, raw RMS values, dB reduction, and trial-to-trial spread. Phase 4's digital `ANC_PERFORMANCE` is a separate core regression and is not the acoustic result for this setup.

## Acceptance gates

Before relying on an acoustic measurement, verify the new record-marker packing and FIFO path in RTL simulation; rebuild the combined bitstream; compile `kr260_anc_tool.c` on the KR260; run the existing `selftest`, Phase 4, loopback, WAV play/record regressions; and perform a real 30-second live capture without record overflow, DMA timeout, marker gaps, or ANC faults. Compare the raw channels from `live-record` against the existing `record` command in a stable diagnostic setup. A clean x86 compile or RTL unit test alone does not establish board operation.
