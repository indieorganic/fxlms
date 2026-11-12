# Fresh, non-repeating noise experiment — 2026-11-12

The current FPGA FxLMS did not demonstrate useful cancellation of fresh broadband noise. Normalized adaptation improved the held-out MATLAB result modestly, but the measured reference predictability and secondary-path timing also constrain performance. No algorithm change has been deployed.

## Procedure and validity

Two independent Gaussian seeds (20261112 training, 20261113 validation) were filtered by a sixth-order Butterworth 100–5000 Hz bandpass at 48 kHz. After discarding two seconds of filter startup, each 40-second file contains unique noise; playback never loops. Each file is replayed once for ANC off and once for ANC on to permit matched comparison. Each has 80 distinct half-second blocks; absolute normalized autocorrelation at 0.5, 1 and 2 seconds is below 0.0016 (`nonrepetition.json`). Band edges are filter cutoffs, not brick-wall limits.

Stimulus peak 0.04 FS; host master 50%, verified throughout playback; reference/error gains 0.5/0.5. Existing FxLMS uses 1050 controller taps, 750 SHAT taps, mu 280/Q23, output gain −65536/Q23, limiter 65536 and external guard 58982. Each capture contains 3 seconds off, 24 seconds in the test state, and 3 seconds off, sampled at 24 kHz. OFF captures run with zero output gain. All four captures contain 720000 frames and pass validity, transport, marker and guard checks without clipping. See `captures.json` and per-run guard/marker files.

The FXD2 diagnostic image records raw reference, raw error, accepted DAC and core transactions synchronously. Both ON traces have exact input-to-previous-audio-frame correspondence and zero steady DAC mapping mismatches. All **1,152,019 ON controller outputs** match the previously validated Q23 MATLAB MEX replay exactly. This verifies digital arithmetic, not the accuracy of the acoustic model.

OFF/ON alignment uses reference samples only, from the two ANC-off windows. Correlations are 0.904–0.913 and fitted drift is below 0.024 ppm; both alignments pass. Separate acoustic runs still have ambient and gain variation; tiny attenuation differences are not statistically established benefits or degradation.

## Adaptive results

Positive dB means reduced raw-error AC RMS. Scores use the final six seconds of the 24-second adaptive interval, excluding the final 24 samples. Band scores use a third-order Butterworth bandpass applied forward/backward. These are single matched pairs per seed, not repeated confidence estimates.

| Dataset / implementation | Overall reduction dB | 180–1000 Hz dB | 100–5000 Hz dB |
|---|---:|---:|---:|
| Training, measured FPGA | −0.455 | +0.079 | −0.375 |
| Validation, measured FPGA | −0.306 | −0.129 | −0.264 |
| Validation, Q23 simulation | −0.017 | −0.044 | −0.019 |
| Validation, floating fixed-step simulation | +0.0005 | +0.0012 | +0.0005 |
| Validation, normalized floating simulation | +0.583 | +0.840 | +0.622 |

The floating fixed-step comparison preserves the existing scalar mu and ADC/DAC quantization while replacing filter/adaptation arithmetic with floating point. Merely widening arithmetic does not solve convergence at this operating level and duration. In the Q23 closed-loop simulation, every candidate update is below one weight LSB; arithmetic-floor truncation produces only zero or −1 LSB updates (validation: 304095469 zero and 300715031 minus-one updates). This is a biased small-update regime, not simply all-zero adaptation.

Normalized mu was selected on training only from 0.0001/0.001/0.01/0.05. Mu 0.001 won among candidates without modeled clipping, limiting or guard trips. Mu 0.01 and 0.05 tripped the modeled guard and are rejected, not counted as successful trials. The normalized candidate uses a capped normalized step, small leakage and bounded weights; see `run_models.m` and `compare_algorithms_mex.c`. Its validation DAC peak is 0.000458 FS, with no modeled guard trips, clipping, limiting or coefficient clamps. Removing the provisional reference-feedback model changes its band result from 0.840 to 0.838 dB. This sensitivity check does not validate the remaining plant assumptions.

## Timing and prediction

All predictor coefficients and regularization choices are trained on the training recording, then evaluated on the independent noise seed. These scores use the OFF recording from 4–28 seconds, discarding the first two seconds of prediction; they are not the same scoring window as the adaptive table.

| Held-out diagnostic | Overall dB | 180–1000 Hz dB |
|---|---:|---:|
| 1050-tap prediction using present/past reference | 3.028 | 3.937 |
| Same predictor structure with reference delayed 25 samples | 1.311 | 1.864 |
| Fixed causal controller fitted through the measured secondary path | 1.208 | 1.240 |

The reference/error correlation peaks at +11 samples (error follows reference), whereas the measured secondary impulse peak plus one-frame command scheduling is 25 samples. Their difference suggests insufficient preview for some components, but neither impulse peak is a pure propagation delay and this is not a proof of a hard causal limit. The delay sweep and full-path controller provide stronger practical evidence that timing matters. The fixed causal controller is a regularized candidate, not a proven optimal controller or acoustic performance bound; it neglects speaker-to-reference feedback. Its held-out DAC peak is 0.00358 FS and the modeled guard bound does not clip it.

Validation error-power-weighted coherence is 0.657 in 180–1000 Hz. The associated optimistic noncausal spectral estimate is 4.65 dB; it does not include causality, actuator limits or achievable controller structure. Fresh noise therefore also exposes incomplete reference predictability that the earlier highly tonal stimulus concealed.

## Interpretation and next step

Two issues are visible: very weak/bias-prone adaptation at the current fixed scaling, and a physical prediction/timing constraint. The exact recorded-input replay rules out a discrepancy between this FPGA arithmetic and its digital reference; it does not establish a perfect acoustic simulation. The measured FPGA/model difference of a few tenths of a dB is not resolved by this experiment.

Next, move the reference microphone closer to the noise source, away from ANC-speaker feedback, to increase acoustic preview; repeat the independent-noise measurement and fresh secondary-path calibration. Use the held-out causal prediction and plant-aware controller result to decide whether the geometry supports worthwhile broadband cancellation before porting normalization. A wider weight/update accumulator with unbiased rounding and normalized adaptation is a simulation candidate, not an accepted hardware configuration.

## Reproduction and state

- `capture_noise.py`, `guard_capture.py`: acquisition and stimulus generation. Physical reruns require the documented board/audio setup and diagnostic deployment.
- `prepare_comparison.py`: per-seed trace validation, reference-only alignment and MATLAB inputs.
- `analyze_causality.py`: held-out causal prediction and fixed-controller feasibility.
- MATLAB: `addpath('/data/fxlms/lab/results/2026-11-12_fresh_noise_experiment'); run_models`.
- `plot_results.py`: summary figure from saved JSON; no hardware access.

Models reuse `../2026-11-11_secondary_delay_validation/measured_paths.mat` and `capture_shat.hex`; the physical secondary impulse peak is 24 samples, with a separate one-frame controller-command schedule. The weak reference feedback estimate remains provisional. No fresh path identification was performed in this experiment, so conclusions assume the previously calibrated geometry remains applicable. The new Q23 simulator passes an exact 8192-sample comparison with the prior validated simulator; floating zero-reference identity also passes. Full recorded-input replay passes both seeds.

Production `kr260_axil_dma_engine3` was restored and verified with SHA-256 `ee7b38cb54c322aff4e1156fd73ef4ef3b3e4e325c66832461120d9c26c771ab`. ANC and host playback are stopped, output muted; host master remains 50%. See `restored.json`. No production RTL/tool source changed.
