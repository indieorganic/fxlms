# ANC3 real-noise comparison — 2026-11-17

Board: `192.168.2.226`, app `kr260_anc3`, version `0x414e4333`, build commit
`a7a662e`. See `deployment.json` for the image hash and tool/UIO mapping.
The four real recordings under `wave/` were used; the synthetic file was excluded.
Two repetitions rotate pattern and core order. Each pattern/repetition has its
own ANC-off baseline followed by all three cores. Each capture lasts 30 seconds:
3 seconds before ANC, 24 seconds ANC, 3 seconds after. Analysis uses seconds 5–26.

## Results

Positive dB denotes reduction; negative dB denotes growth. The main table is the
median of two **off-window-adjusted 180–1000 Hz estimates**, not a proof of
repeatable cancellation. The correction adds the ANC-off level difference
between each active trial and its paired baseline to their raw band-level
reduction. It compensates for a constant level shift, but cannot remove
nonstationary background changes within a run.

| Real-noise pattern | Reference-only | FxLMS | anc-engine |
|---|---:|---:|---:|
| airplaneinterior | +1.42 dB | +1.22 dB | +1.45 dB |
| citynoise | +1.50 dB | +2.24 dB | +0.75 dB |
| citypark | +0.52 dB | +0.01 dB | +0.20 dB |
| factoryfan | +0.55 dB | +0.38 dB | +0.85 dB |

Raw paired 180–1000 Hz level differences, before the off-window correction:

| Real-noise pattern | Reference-only | FxLMS | anc-engine |
|---|---:|---:|---:|
| airplaneinterior | +0.82 dB | +1.13 dB | +1.04 dB |
| citynoise | +4.84 dB | +3.10 dB | +3.81 dB |
| citypark | +0.31 dB | -0.59 dB | -0.34 dB |
| factoryfan | +0.52 dB | +0.22 dB | +0.67 dB |

Repeat-level adjusted estimates:

| Pattern | Core | Repetition 1 | Repetition 2 |
|---|---|---:|---:|
| airplaneinterior | reference | +1.27 dB | +1.57 dB |
| airplaneinterior | fxlms | +2.83 dB | -0.38 dB |
| airplaneinterior | engine | +2.70 dB | +0.20 dB |
| citynoise | reference | +2.01 dB | +1.00 dB |
| citynoise | fxlms | +5.19 dB | -0.70 dB |
| citynoise | engine | +1.42 dB | +0.08 dB |
| citypark | reference | +0.08 dB | +0.97 dB |
| citypark | fxlms | +0.02 dB | -0.00 dB |
| citypark | engine | +0.05 dB | +0.35 dB |
| factoryfan | reference | +0.48 dB | +0.61 dB |
| factoryfan | fxlms | +0.45 dB | +0.32 dB |
| factoryfan | engine | +0.77 dB | +0.92 dB |

## Validity and limits

- Completed schedule: **True**; 32/32 captures valid.
- Disabled cores: `{}`. Invalid runs are retained and excluded.
- Exact waveform alignment passed the off-reference-window quality gate for
  **12/24** active trials. Remaining comparisons use unaligned
  long-window levels. Weak reference correlation limits a causal interpretation.
- Several ANC-off error levels changed by multiple dB. Therefore large raw
  reductions cannot be attributed entirely to ANC. Examine the corrected
  estimates and their repetition spread; no precise winner is established
  when these differences are comparable to drift or trial variability.
- These short source recordings may repeat within the 40-second stimulus;
  `stimuli.json` records source duration, scaling and hashes. This is real
  recorded noise, not fresh non-repeating broadband noise.
- Ordinary recording startup transients are excluded from performance windows;
  full-capture peaks are retained for safety validation.

## Settings and calibration

Host master was 50%, checked every 0.5 seconds after playback opened; each mono
stimulus was peak-normalized to 0.02 FS. Reference/error gains were 1.0/0.5.
The common DAC limiter was 65536 Q23 and external guard was 58982 Q23.
FxLMS output gain was -131072 Q23; anc-engine output was +131072 Q23
(magnitude 0.015625). Opposite polarities follow their existing update conventions.
Engine mu was its default 24576 Q15 and objective 0. Engine hardware raw-error
protection remained active. Reference-only used direct DAC mapping, enable
8388607 and its existing frozen 256-tap Q29 FIR, ramp step 64, plus its internal
pre-limiter protection. The error mic never updates reference-only coefficients.

Two fresh 20-second secondary-path identification probes at +131072 Q23 passed.
Tap correlation was **0.998221**, relative L2 difference
**6.02%**. Both adaptive cores used
`identify_b_shat.hex`; engine identification gain/error gain were 0.015625/0.5.
This checks online estimate repeatability, not an independent physical-path fit.
Reference-only retained its existing filter; it was not redesigned on these
recordings. Thus this compares the current configurations, not optimally tuned
versions of each algorithm.

## Evidence and reproduction

`run_test.py` acquires guarded captures and always stops host playback and mutes
output in cleanup. It refuses to overwrite `results.json`. `guard_capture.py`
is the ANC3-version-specific external DAC guard. `analyze.py` computes paired
levels, ANC-off alignment quality, drift adjustment and spectral plots.
`write_report.py` generates this report. Raw microphone WAVs, markers, guard
reports and host-volume samples are preserved. `comparison.png` shows adjusted band estimates and raw
paired total AC levels; `error_spectra.png` shows error spectra; `summary.csv` includes
adjusted estimates and repetitions. Use `analysis.json` for per-trial details.

ANC3 remains loaded with output gain 0 and mute 1. Playback is stopped.
No results were committed automatically.
