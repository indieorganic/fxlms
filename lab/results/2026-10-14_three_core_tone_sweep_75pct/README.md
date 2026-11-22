# Three-core ANC tone sweep at 75% host volume

Rerun requested after the host-to-microphone signal was restored. Board
`192.168.2.226`, FXE1 image, matching `engine_test/kr260_anc_tool`.
The prior incomplete/cancelled sweep `../2026-10-14_three_core_tone_sweep/` was
removed from the working tree on 2026-11-22 (in git history at `5fff5bf`).

## Procedure

Nine separate sine tones: 200–1000 Hz in 100 Hz steps. For each frequency,
test FxLMS, Aurras, then anc-engine. Host master volume stays at 75%, each
tone has 6% PCM peak, and both core input gains are 0.5. Raw stereo captures
bypass the core input gains. Microphones and physical speaker controls are
not adjusted by the script.

A one-second raw preflight checks the requested tone in both channels,
with ±5 Hz tone-band RMS above 0.0003 FS, peak below 0.8 FS, and no clipping.
Each ANC capture is 3 seconds off, 12 seconds on, 3 seconds off, at 24 kHz,
24-bit, 432,000 samples per channel. Adaptive state starts fresh each trial.

Fresh path identification uses a +0.03125 digital probe gain with the host
tone off. Both raw ID channels were unclipped (reference peak 0.0471 FS,
error peak 0.2506 FS). The same measured SHAT is used for both adaptive
cores. Aurras uses the existing fixed FIR, delay 12 samples, tap gain 0.1;
it is not an optimized reference-to-error cancellation filter.

| Core | Command | Output gain |
|---|---|---:|
| FxLMS | `live-record` | -0.25 |
| Aurras | `aurras-record` | +0.5 |
| anc-engine | `engine-record` | +0.015625 |

All cores retain the prior attempt's 0.0078125 FS output limiter. The board
wrapper polls DAC peak every 20 ms and sets gain zero/mute if it reaches
0.0070312 FS (90% of that limit). It also enforces a timeout. Guarded runs
retain diagnostic recordings but have no reported attenuation result.
This is a comparison of these configurations, not an equal-output ranking.
No algorithm, bitstream, coefficient adaptation rule or physical output
gain calibration is changed during this sweep.

## Analysis and reproduction

`run_sweep.py` performs identification and captures; `guard_capture.py`
runs on the board. Copy these scripts into a fresh `lab/results/` directory
to repeat. Use `/usr/bin/python3 run_sweep.py`; `--resume` skips completed
trials using the original identification. Network and host audio access are
required. Do not resume across changes to the physical setup.

`/usr/bin/python3 analyze_sweep.py` writes `analysis.json`, `summary.csv`,
`tone_sweep.png`, `convergence.png`, and `spectra.png`. Equal two-second
windows end 0.5 seconds before ANC starts and stops; the post window starts
0.5 seconds after ANC stops. Tone RMS integrates Welch PSD over nominal
frequency ±5 Hz with 1 Hz bins. Positive attenuation means quieter.
Full-band AC RMS, above-2-kHz energy, clipping, reference change and quiet
baseline drift are reported independently. For guarded trials, diagnostic
windows use the planned capture timeline and attenuation is null.

One trial per core/frequency; no repeatability confidence interval. Existing
60 Hz hum and background noise remain in the raw recordings. A reduction
of one tone does not demonstrate broadband ANC improvement. SHAT and output
gain differ in effective scaling; this experiment does not validate that
model or optimize each core's gain/polarity.

## Results

Completed **27 core/frequency combinations**, plus one failed 600 Hz FxLMS attempt followed by a successful retry. All tone preflights passed.

Positive values mean error-microphone tone reduction; negative values mean louder.

| Hz | FxLMS tone (dB) | Aurras tone (dB) | anc-engine measured change (dB) |
|---:|---:|---:|---:|
| 200 | Guard / invalid | -4.14 | +0.09 |
| 300 | Guard / invalid | +2.12 | +0.05 |
| 400 | Guard / invalid | +8.20 | +0.09 |
| 500 | +19.60 | -7.64 | +0.11 |
| 600 | +20.24 | -1.79 | -0.12 |
| 700 | Guard / invalid | +2.30 | +0.03 |
| 800 | Guard / invalid | +4.92 | -0.13 |
| 900 | Guard / invalid | +3.09 | +0.08 |
| 1000 | Guard / invalid | -2.32 | +0.15 |

**FxLMS:** Valid 500/600 Hz tone reductions were 19.60/20.24 dB, but full-band error AC RMS reductions were only 0.80/1.69 dB. The other seven frequencies reached the configured DAC peak guard. This does not establish their unrestricted performance. At 700 Hz the recording tool rejected the marker contract and did not save raw capture WAVs; logs and guard telemetry are retained. The first 600 Hz attempt had the same marker rejection; its retry passed. The cause of marker fragmentation has not been diagnosed.

**Aurras:** Best tone reduction was 8.20 dB at 400 Hz (5.32 dB AC RMS reduction). Four tones worsened: 200, 500, 600, and 1000 Hz. This remains the simple delay-only FIR, not an optimized filter.

**anc-engine:** DAC peak was exactly zero at 200–900 Hz. At 1000 Hz its maximum was 20 Q1.23 counts (0.00000238 FS, approximately -112.5 dBFS peak). The measured changes of -0.13 to +0.15 dB are therefore not meaningful evidence of active cancellation. All nine captures processed about 288,006 samples with zero output/internal saturation, weight clamps and watchdog trips; final output-power telemetry was zero. Supervisor resets did occur: 10 at 300 Hz, 11 at 700 Hz, and 2 at 900 Hz; all other frequencies had zero. (Corrected during the subsequent anc-engine review.) The reason for negligible output is not established by this sweep.

**Capture checks:** 26 final raw recordings were saved, all without ADC clipping. All 27 post-trial hardware status checks reported zero live faults, recording overflow and capture drops; one recording was nevertheless rejected for invalid markers. The 600 Hz retry selection is explicitly retained and should not be interpreted as a repeatability pass. For saved captures, post/pre tone baseline drift remained within 0.46 dB.

**Final state:** Playback stopped; FPGA audio enable 0, output gain 0, output mute 1. Host volume remains 75%. No source, tool or bitstream changes were made. Results are not committed.

Files: `summary.json` includes acquisition settings and guard results; `analysis.json` / `summary.csv` hold measurements; `tone_sweep.png`, `convergence.png`, and `spectra.png` provide plots. Raw WAVs, hardware markers, identification coefficients, preflight recordings and per-run status files are alongside them.
