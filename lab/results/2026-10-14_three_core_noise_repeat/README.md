# Three-core synthetic-noise repeat — 2026-10-14

Board: 192.168.2.226, existing FXE3 app and matching tool. Three repetitions
per core, with rotating order: FxLMS/engine/Aurras, engine/Aurras/FxLMS,
Aurras/FxLMS/engine. Each trial has 3 seconds ANC off, 24 seconds ANC on,
and 3 seconds off. Equal settled 2-second windows are analyzed.

The exact previous `noise2.wav` contains 300/440/600 Hz tones and 180–1000 Hz
Gaussian noise. Host volume is set to 75% after playback starts and monitored.
Input gains are 0.5/0.5; output gain magnitude is 0.015625, negative for the
legacy FxLMS convention and positive for engine/Aurras; limiter is 65536 Q23.
Engine mu is 24576 with ID gain/error gain 0.03125/0.5 and objective 0.

All coefficients are reused from the preceding shared-ANC calibration:
`../2026-10-14_shared_anc/calibration/error_shat.hex`, `aurras_750.hex`, and
its strict manifest. No fresh identification or fitting is performed. This
keeps the algorithms and coefficients comparable to the previous runs but
cannot compensate for subsequent changes to the physical acoustic paths.

Every trial includes a microphone preflight. All cores use an external DAC
peak/timeout monitor (peak threshold 58982 Q23). Aurras and engine additionally
have the shared raw-error hardware guard; FxLMS does not. Clipping and raw-error
growth for FxLMS are checked after capture, not continuously by hardware.
Invalid captures and more than 3 dB total error growth stop the sequence.
Performance targets are ≥1 dB total AC RMS reduction and ≤1 dB growth above
4 kHz, independent of capture validity.

## Reproduce

Offline analysis:

```bash
/usr/bin/python3 lab/results/2026-10-14_three_core_noise_repeat/acoustic/analyze_comparison.py
```

`acoustic/run_comparison.py` plays host audio and operates the board. Preserve
this directory and use a fresh result directory for another test. `--resume`
skips completed trials; it does not repeat them. All raw microphone WAVs,
per-frame markers, volume readings, guard reports and command logs are retained.

## Results

All nine trials were valid and passed the stated performance gates, with no
raw clipping, guard trips, transport faults or monitored volume changes.
ANC and playback are stopped; final board controls were [0, 0, 1]
(audio disabled, gain zero, mute asserted). Positive reduction means quieter.

| Core | Median total RMS reduction (dB) | Range (dB) | Median non-tone reduction (dB) |
|---|---:|---:|---:|
| fxlms | 4.69 | 4.57–4.85 | -0.77 |
| engine | 5.72 | 5.69–5.94 | -0.80 |
| aurras | 1.81 | 1.60–1.93 | -0.60 |

The non-tone metric covers 180–1000 Hz excluding only the injected
300/440/600 Hz tones (±5 Hz). All three cores increased that band; the observed
benefit is tonal and does not demonstrate broadband-noise cancellation.
Use `analysis.json` field `injected_non_tone`; the runner's original
`noise_only` field additionally excludes monitored 200/500 Hz bins.

![Three-core total RMS reduction](acoustic/comparison.png)

Engine gave the strongest total reduction in this repeated, rotating-order
comparison, followed by FxLMS and Aurras. This conclusion applies to this
noise pattern, calibration, gain settings, and microphone/speaker arrangement.
