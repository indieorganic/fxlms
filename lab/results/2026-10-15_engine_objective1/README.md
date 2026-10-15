# Objective-1 build and TCAR test — 2026-10-15

**Build/digital verification passed; acoustic acceptance failed.** Objective 1 hit the external DAC guard approximately 0.44 s after ANC started. Its capture is diagnostic only. The second objective-1 trial was skipped. Objective 0 was restored and passed the final baseline control.

Full implementation, build commands, verification and failure interpretation: [design note](../../../docs/anc_engine_objective1.md).

## Matched TCAR results

Positive reduction means quieter; scores use the final eight seconds of ANC versus the same window in a separate matched 30-second OFF replay. Mu 24576, gain +0.015625, input gains 0.5/0.5 and protections unchanged. These are filtered TCAR tests, not the original unfiltered car spectrum.

| Trial | Objective | Valid | Overall dB | 180–300 Hz dB | 180–1000 Hz dB | 4–12 kHz dB | Reference band change dB |
|---|---:|---|---:|---:|---:|---:|---:|
| baseline1 | 0 | yes | +0.324 | +0.897 | +0.509 | -0.083 | +0.106 |
| objective1_r1 | 1 | **NO** | — | — | — | — | — |
| baseline2 | 0 | yes | +0.389 | +0.802 | +0.575 | +0.102 | -0.037 |

The two objective-0 controls remain similar (0.51 / 0.57 dB in 180–1000 Hz). No valid comparison score is available for objective 1. Its observed DAC peak was 60448 Q23 versus guard 58982, below limiter 65536. Raw microphones did not clip. Transport was valid and all 720000 samples retained, but the guard mute invalidated ANC markers. Internal saturation/clamp totals include adaptation after muting and cannot establish the pre-trip root cause.

## Evidence

- `package.json`, `build.log`, `synthesis.log`, `timing.rpt`: built objective, source hashes, timing.
- `objective1_reference.log`: independent C/RTL reference pass.
- `run_sim.sh`, `top_objective0.log`, `top_objective1.log`, `guard.log`: Xcelium propagation/top/guard tests.
- `deploy_board.py`, `deployment.json`, `validate_board.py`, `silent_validation.json`: hash-verified deployment, aarch64 compilation, digital and silent checks.
- `initial_load_failure.txt`: initial load failure and successful retry; cause unestablished.
- `switch_app.py 0`, `switch_objective0.log`: baseline restoration and smoke test.
- `acoustic/plan.json`, `run_compare.py`: planned ABBA comparison, stopped for objective-1 guard event. `summary.json.complete=false` intentionally records that the four-run acoustic plan did not complete.
- `acoustic/`: matched OFF and ANC raw WAVs, frame markers, protection reports and telemetry. Objective-1 files must not be scored as valid attenuation.
- `comparison.json`, `objective_comparison.png`: accepted baseline scores and failed-trial status.
- `calibration/error_shat.hex`: same-day measured path, inherited from the preceding TCAR tests after the microphone was restored. No subsequent setup change reported.

The new bundle and matching XSA are retained under kr260_dma/fpga. The active board app is the original `kr260_axil_dma_engine3` (objective 0), ANC disabled/output muted and host playback stopped. Existing baseline bundle was not replaced. No commit was made.

Audio attribution: DEMAND TCAR/ch08.wav, Joachim Thiemann, Nobutaka Ito, Emmanuel Vincent, https://zenodo.org/records/1227121. Audio/adaptations CC BY-SA 3.0: https://creativecommons.org/licenses/by-sa/3.0/. Source preparation and download scope: ../2026-10-15_tcar_check/source/ATTRIBUTION.md. The first 45 s were resampled to 24 kHz, filtered 180–1000 Hz, normalized to 6% peak and endpoint faded.
