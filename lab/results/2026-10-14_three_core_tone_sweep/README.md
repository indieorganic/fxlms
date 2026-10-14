# Three-core single-tone sweep, 200–1000 Hz

Requested comparison: nine separate host-speaker tones in 100 Hz steps, using
FxLMS, the Aurras fixed FIR, and anc-engine on KR260 `192.168.2.226`.

## Procedure and settings

- FXE1 image, app `kr260_axil_dma_engine`; matching on-board tool under
  `/home/ubuntu/kr260_axil_dma/engine_test/`.
- Host analog speaker output, stereo sine at 24 kHz, 16-bit, 6% PCM peak,
  50 ms fades. No host sink volume or physical speaker control adjustment.
- Each frequency runs FxLMS, Aurras, then anc-engine. Each core starts with
  fresh state. A one-second raw stereo preflight precedes each capture.
- Each capture: 3 seconds ANC off, 12 seconds ANC on, 3 seconds off;
  432,000 raw samples per microphone, 24 kHz, 24-bit. Left is reference,
  right is error. Both core input gains are 0.5; raw captures bypass them.
- Fresh secondary-path identification is shared by the two adaptive cores.
  The initial +0.25 digital probe gain clipped 1,769 error samples; that
  attempt is retained under `clipped_id_attempt/` and its SHAT is not used.
  The retry uses +0.03125 digital probe gain (Q1.23 262144).
- Aurras uses the existing 750-tap delay-only FIR, tap 12 = 0.1. It is a
  fixed comparison baseline, not a measured or optimized cancellation FIR.

| Core | Output gain (Q1.23) | Gain fraction |
|---|---:|---:|
| FxLMS | -2097152 | -0.25 |
| Aurras | 4194304 | +0.5 |
| anc-engine | 131072 | +0.015625 |

These are tests of the listed configurations, not equal-output algorithm
rankings. anc-engine starts at 1/16 of the +0.25 setting that diverged in
the preceding broadband test. All cores have an output limiter of 65536
Q1.23 (0.0078125 full scale). A board-side wrapper polls the DAC peak every
20 ms and latches zero gain/mute if the peak reaches 58982 (90% of the
limiter), or the capture exceeds 40 seconds. Such captures are flagged as
guarded and excluded from attenuation summary curves. Polling is not a
sample-by-sample protection mechanism. The available ADC peak register
measures reference only; error clipping is checked in the recorded WAV.

## Analysis

`analyze_sweep.py` uses equal two-second windows ending 0.5 seconds before
the ANC-on and ANC-off transitions, and a two-second post window starting
0.5 seconds after ANC ends. The tone measurement integrates Welch PSD
within ±5 Hz of the nominal tone, with 1 Hz bins, accommodating independent
host and FPGA audio clocks. Positive reduction means quieter at the error
microphone. Full-band AC RMS, energy above 2 kHz, clipping, reference level
change, and before/after off-baseline drift are reported separately.

Each point is a single trial. Baseline drift or reference contamination by
the cancellation speaker limits attribution. Narrowband reduction alone
does not establish useful broadband cancellation or absence of oscillation.
The identification gain, output polarity, and gains are recorded explicitly;
this sweep does not calibrate the effective secondary path at every output
setting or optimize any core.

## Reproduce

Run `/usr/bin/python3 run_sweep.py` with access to the board and host audio
server. The runner refuses to overwrite `summary.json`; copy the scripts
into a fresh directory under `lab/results/` for a repeat. Keep the room,
microphone positions and speaker controls fixed. The runner records the
host sink state, board status, raw WAVs, markers and guard telemetry.
Then run `/usr/bin/python3 analyze_sweep.py` to regenerate `analysis.json`,
`summary.csv`, `tone_sweep.png`, `convergence.png`, and `spectra.png`.

## Status: cancelled

The user cancelled this sweep to verify the reference microphone first.
The first four completed captures are retained as diagnostic evidence; they
do not constitute the requested 27-point comparison. At 200 Hz the reference
channel was dominated by 60 Hz hum and the requested tone failed the added
tone-specific preflight criterion. The host sink reported volume 62/65536.
A 300 Hz Aurras capture was interrupted. The subsequent reference-mic test
is saved in `../2026-10-14_ref_mic_check/`. Do not resume this sweep without
a new instruction and a verified host-to-reference acoustic signal.
