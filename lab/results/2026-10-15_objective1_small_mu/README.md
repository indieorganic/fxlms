# Objective-1 small-mu TCAR test — 2026-10-15

## Purpose and method

The objective-1 trial at mu 24576 hit the external DAC guard. This experiment tests mu 256, 512, 1024, 2048 sequentially, with no increase in output gain or guard limits. Each higher setting is attempted only if the preceding trial passes capture validity, raw clipping, protection, and zero internal saturation/clamp/limiter checks. Any nonzero saturation/clamp count stops the sweep conservatively.

Offline pre-guard signal inspection (`inspect_update_scale.py`, `update_scale.json`) compared first-difference versus DC-rejection/low-pass processing on the same first 0.3 s of recorded inputs. The zero-lag error-times-filtered-reference RMS proxy was 14.44× larger for objective 1. This floating-point diagnostic omits normalization, quantization, full tap gradients and feedback evolution: **it is not a bit-exact replay, stability prediction, or proven root cause**. Hardware establishes whether the tested smaller steps operate without tripping protection.

## Conditions

- Board 192.168.2.226; separately named objective-1 FXE3 app, installed hash verified before loading.
- Bitstream SHA-256 `6a16b60b87e395b654338abcce159fabf7f1fb7f9808d4c64876a9e74355f215`.
- Output +0.015625 (131072 Q23), input gains 0.5/0.5, limiter 65536, external DAC guard 58982, hardware raw-error guards unchanged.
- Same-day SHAT from preceding objective comparison; true identification gain metadata +0.03125 / 0.5. No subsequent physical setup change reported.
- Filtered TCAR first 45 s, mono 24 kHz, 180–1000 Hz, 6% digital peak, host master verified 75%, unity playback stream.
- Each trial starts from zero weights, with its own matched 30 s ANC-off replay and 30 s capture (3 s before, 24 s ANC, 3 s after).
- Score final 8 s against the corresponding OFF window. Positive dB means quieter. Early/late same-run diagnostics are not scored because source loudness varies.

## Results

| Phase | Mu Q15 | Valid | 180–1000 Hz dB | 180–300 Hz dB | Overall dB | 4–12 kHz dB | Reference band change dB |
|---|---:|---|---:|---:|---:|---:|---:|
| objective1 | 256 | yes | +0.698 | +1.414 | +0.426 | -0.202 | -0.046 |
| objective1 | 512 | yes | +0.605 | +1.459 | +0.415 | -0.032 | +0.133 |
| objective1 | 1024 | **NO** | — | — | — | — | — |

Best observed setting: **mu 256**, 0.698 dB reduction at 180–1000 Hz and 1.414 dB at 180–300 Hz. This is a candidate from one trial, not a confirmed optimum.

Requested sequence completed: False. Objective 0 restored: True.

Stop reason: Command '['/usr/bin/python3', '/data/fxlms/lab/results/2026-10-15_objective1_small_mu/acoustic/run_mu.py', '--job', 'mu1024', '--resume']' returned non-zero exit status 1.

Mu 1024 reached DAC peak 60512 Q23 against external guard 58982 at 18.395 s after command start (about 15.4 s after ANC began). The external guard muted output and the experiment stopped; mu 2048 was skipped. Raw microphones did not clip. The board tool reported capture_valid=1 and exit 0, but the independent guard report has tripped=true, so the runner correctly marked the acoustic trial invalid. Do not use the board marker alone to accept this run. The final output-saturation count of 135 includes the period after muting and does not locate the pre-trip cause. No weights were clamped.

Reference-band changes are reported because background/playback variation can affect these small reductions. Playback and capture are not hardware-trigger synchronized. A reference-adjusted diagnostic is retained in analysis.json, but acoustic feedback may itself affect the reference; it is not independent proof of cancellation. Raw microphone clipping, internal output saturation, coefficient clamps, limiter counts and guards must be interpreted separately.

The prior objective-0 controls achieved 0.509 / 0.575 dB over 180–1000 Hz, but those were earlier runs. A new interleaved objective-0/objective-1 confirmation is needed before claiming one objective is better. No objective-2 image was built or tested in this experiment.

## Evidence and reproduction

- `run_experiment.py`: load verified objective 1, execute the sequence and restore objective 0 even on a test failure. It refuses to overwrite experiment.json.
- `switch_app.py`: app/hash checks, clock/selftest/capture checks for loading and restoration.
- `acoustic/run_mu.py`, `plan.json`: bounded recording plan; use a fresh result directory for another experiment.
- `acoustic/`: raw matched OFF/ANC recordings, markers, telemetry and guard reports.
- `analyze.py`, `report.py`: tables, plot and result summary.
- `mu_comparison.png`, `analysis.json`, `result.json`, `experiment.json`: results and status.
- `sandbox_attempt.json`: initial attempt could not access network; no hardware action occurred. Authorized rerun is recorded in experiment.json.

Original source: DEMAND TCAR/ch08.wav, Joachim Thiemann, Nobutaka Ito, Emmanuel Vincent, https://zenodo.org/records/1227121. Audio/adaptations CC BY-SA 3.0, https://creativecommons.org/licenses/by-sa/3.0/. Processing/download scope: ../2026-10-15_tcar_check/source/ATTRIBUTION.md.

No FPGA/tool defaults were changed. Host playback stopped; board restored to objective 0, ANC disabled and output muted. No commit was made.
