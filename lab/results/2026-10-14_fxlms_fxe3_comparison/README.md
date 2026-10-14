# FxLMS comparison on FXE3 — 2026-10-14

Repeat of the preceding shared-ANC acoustic test with the legacy FxLMS core on
192.168.2.226. The FXE3 app and tool are unchanged. Test evidence and summary
are under `acoustic/`; this run does not overwrite the engine/Aurras results.

## Method

Three repetitions each of 200 Hz, 500 Hz, and the identical mixed-noise WAV
(300/440/600 Hz tones plus 180–1000 Hz noise). WAVs and the measured error SHAT
are reused from `../2026-10-14_shared_anc/`; no new identification is performed.
Input gains are 0.5/0.5, limiter 65536 Q23. FxLMS uses its established native
negative output polarity: −131072 Q23 (−0.015625), matching the previous
controllers' gain magnitude. FxLMS loads the measured SHAT directly using its
existing tool contract; the engine-specific SHAT scaling and mu options do not
apply. This compares configured controllers, not identical adaptation equations.

Host output is 75%, applied after playback starts and monitored throughout.
ANC lasts 12 seconds for tones and 24 seconds for mixed noise, with 3-second
off baselines on either side. Equal settled 2-second windows produce reductions.
Positive reduction means quieter at the error microphone. Predeclared targets:
≥3 dB at the injected tone or ≥1 dB mixed-noise total AC RMS, and ≤1 dB growth
at 4–12 kHz. Capture validity and performance are reported separately.

FxLMS does not have the shared Aurras/engine raw-error hardware guard. The same
external wrapper polls DAC peak and enforces a 58982 Q23 threshold and timeout;
raw clipping and error growth are checked from each completed capture. Do not
interpret absence of a DAC trip as continuous raw-error hardware protection.
Runs stop on invalid capture or more than 3 dB total RMS growth.

## Reproduction

Offline plots and metrics:

```bash
/usr/bin/python3 lab/results/2026-10-14_fxlms_fxe3_comparison/acoustic/analyze_comparison.py
```

`acoustic/run_comparison.py` performs real host playback and board recording.
Use a fresh evidence directory for another run. `--resume` skips saved trials;
it does not repeat a completed test. Raw WAVs, frame markers, guard records,
volume readings and command outputs are retained. The engine/Aurras comparison
was performed earlier, so differences between sessions can also reflect acoustic
or microphone drift; this is not an interleaved three-controller experiment.

## Results

All nine trials were valid and passed the stated performance targets. No raw
clipping, DAC guard trips, transport faults or monitored volume changes occurred.
Host playback is stopped; final board audio controls were disabled, gain zero,
mute asserted.

| Stimulus | Median reduction (dB) | Range (dB) |
|---|---:|---:|
| 200 | 35.79 | 35.20–36.31 |
| 500 | 22.98 | 22.86–23.62 |
| noise2 | 4.60 | 4.52–4.60 |

The mixed-noise non-tone band (180–1000 Hz excluding 300/440/600 Hz ±5 Hz)
had median reduction **-0.97 dB**, range -1.24–-0.70 dB: it grew,
so this is not evidence of broadband-noise cancellation.

![FxLMS reductions](acoustic/comparison.png)

The previous engine/Aurras medians were respectively 29.28/1.31 dB at 200 Hz,
32.04/−2.28 dB at 500 Hz, and 6.19/1.64 dB mixed-noise total RMS. Treat these as
sequential session comparisons, with the setup/drift limitations above.
