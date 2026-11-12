# Fresh-noise repeat after moving the reference microphone

2026-11-12. Moving the reference mic improved the timing and causal-model diagnostics, but the existing FPGA FxLMS still did not demonstrate useful broadband cancellation. Normalized adaptation remains a simulation-only candidate; no production algorithm was changed.

## Comparison with the previous position

The same independent training/validation seeds and identical 40-second, non-looping 100–5000 Hz noise WAVs were used. Each file is played once per OFF/ON run; the waveform does not repeat within a run. SHA-256 equality to the prior experiment and 80 distinct half-second blocks per file are verified in `nonrepetition.json`. Host master remains 50%, stimulus peak 0.04 FS, input gains 0.5/0.5, output gain −65536/Q23, limiter 65536, and external DAC guard 58982. Fresh secondary-path identification and fresh physical plant models were used, so this is not a mic-position-only controlled experiment with every model coefficient held fixed.

Positive dB denotes reduction. Adaptive results below use the held-out seed's final six seconds of the 24-second ANC interval, excluding the last 24 samples. Prediction/feasibility diagnostics use OFF recordings from seconds 4–28, discarding the first two seconds of prediction. They are separate metrics with different windows.

| Metric | Previous position | Moved reference |
|---|---:|---:|
| Reference/error correlation-peak lead, samples at 24 kHz | 11 | 20 |
| Secondary impulse peak plus command scheduling, samples | 25 | 25 |
| Error-power-weighted coherence, 180–1000 Hz | 0.657 | 0.544 |
| Held-out prediction, current/past reference, 180–1000 Hz | 3.937 dB | 2.743 dB |
| Held-out prediction, reference delayed 25 samples, 180–1000 Hz | 1.864 dB | 2.192 dB |
| Plant-aware fixed causal controller, 180–1000 Hz, model only | 1.240 dB | 2.069 dB |
| FPGA measured, 180–1000 Hz | −0.129 dB | −0.093 dB |
| FPGA measured, overall | −0.306 dB | −0.483 dB |
| Normalized floating model, 180–1000 Hz | 0.840 dB | 0.979 dB |
| Normalized floating model, overall | 0.583 dB | 1.043 dB |

The correlation-peak lead increased by nine samples (0.375 ms). Correlation and impulse peaks are not pure propagation delays, so subtracting them does not establish a hard causality limit. The delay sweep and full-secondary-path regression also improve, supporting a timing benefit. However, low-band coherence and undelayed prediction became worse. A stronger reference signal does not automatically provide a better estimate of the error disturbance: raw reference RMS increased from 0.00569 to 0.01171 FS, while error RMS was 0.00856/0.00900 FS in the validation OFF recordings. See `position_comparison.json` for the full comparison.

The fixed causal controller is a regularized 1050-tap candidate, not a proven optimum or guaranteed acoustic bound. It neglects reference feedback. Its modeled peak DAC is 0.006957 FS, close to the guard threshold of about 0.007031 FS; it was **not deployed**. Its 2.069 dB prediction should not be interpreted as a robust hardware configuration.

## Fresh calibration

Five synchronized DAC/mic identification captures passed: error, error repeat, half-amplitude error, reference, reference repeat. Host playback was stopped during identification. Probe output gain was 131072/Q23, half-amplitude gain 65536/Q23, with limiter 65536 and 0.5/0.5 input gains. Each capture had valid markers/transport, zero live faults, and no clipped samples.

The physical error-path FIR peak remains 24 samples (1 ms at nominal 24 kHz), with a separate one-frame controller-to-DAC schedule. Independent repeat prediction SNR is 16.829 dB, R² 0.97925, and repeat FIR relative difference 1.26%. The half-amplitude validation has R² 0.92849 and FIR difference 1.67%. The new physical error FIR differs by 4.11% from the earlier model. Fresh repeated error SHAT was copied to `capture_shat.hex`; its controller-ID peak is 25 samples. Calibration hashes are in `calibration_comparison.json`.

Speaker-to-reference identification is not reliable: independent repeat R² is −0.00052, and the FIRs differ by 93.4%. Treat that feedback estimate as provisional, not a measured strong feedback path. Disabling it in the normalized validation model changes the band result from 0.97946 to 0.97992 dB and overall from 1.04277 to 1.03934 dB. This sensitivity check does not validate all acoustic-model assumptions.

## FPGA and simulation results

All four 30-second noise captures passed without clipping, external guard trips, transport faults or recording overflow. Each contains 720000 frames. Both OFF/ON pairs passed reference-only alignment, with off-window correlations 0.804–0.912 and absolute fitted drift below 0.028 ppm. All 1,152,020 recorded ON controller outputs matched the validated Q23 digital replay exactly. Both traces also passed raw-input/previous-frame mapping and steady accepted-DAC mapping. These checks verify the digital implementation, not the acoustic model.

| Current held-out implementation | Overall dB | 180–1000 Hz dB | 100–5000 Hz dB |
|---|---:|---:|---:|
| Measured FPGA | −0.483 | −0.093 | −0.397 |
| Q23 closed-loop model | −0.032 | −0.126 | −0.034 |
| Floating filter/adaptation, existing scalar mu | 0.0004 | 0.0007 | 0.0004 |
| Normalized floating model | 1.043 | 0.979 | 1.090 |

Training FPGA results were −0.461 dB overall and −0.431 dB in 180–1000 Hz. These are single matched pairs per seed; there are no repeated confidence estimates. Ambient/session differences and model uncertainty prevent attributing every few-tenths-of-a-dB change to ANC. The conclusion is no demonstrated useful cancellation, not a precise estimate of ANC-induced amplification.

The normalized mu sweep again selected 0.001 on training alone from 0.0001/0.001/0.01/0.05. Mu 0.01 and 0.05 tripped the modeled guard and were rejected. The selected candidate has validation DAC peak 0.000397 FS with no modeled guard trip, clipping, limiting or weight clamps. It preserves ADC/DAC quantization and physical gains but uses floating filter/adaptation arithmetic, normalized capped step, leakage and bounded weights; it has not run on the FPGA.

The Q23 model remains in a small-update regime: all candidate updates are below one weight LSB, with 303961461 updates truncated to zero and 300849039 to −1 LSB in validation. Existing-mu floating arithmetic alone still gives negligible adaptation over 24 seconds. Geometry improved causal feasibility, but the current adaptation scaling/arithmetic remains a limitation. The digital replay matched every sample, and the new Q23 plant simulator passed an exact 8192-sample check against the prior validated simulator; floating zero-reference identity also passed.

## Reproduction and retained state

- `deploy_board.py`: deploy/check retained FXD2 diagnostic image and compile the matching tool on aarch64.
- `measure.py`, `analyze_delay.py`: fresh synchronized path measurements and physical FIR models.
- `capture_noise.py`, `guard_capture.py`: matched captures using fresh `capture_shat.hex`.
- `prepare_comparison.py train` / `validation`: trace validation, reference-only alignment and MATLAB export.
- `analyze_causality.py`: train-only predictor fitting and independent-seed evaluation.
- MATLAB: `addpath('/data/fxlms/lab/results/2026-11-12_moved_reference_noise'); run_models`.
- `compare_positions.py`, `plot_results.py`: saved-result comparison and figure.

Raw captures, marker/guard records, stimuli, fitted models, MATLAB outputs and scripts are retained here. `algorithm_comparison.json`, `causality.json`, `delay_report.json`, and `position_comparison.json` contain the numerical results. `summary.png` shows the held-out adaptive and prediction results.

Production `kr260_axil_dma_engine3` was restored and hash-verified (`ee7b38cb54c322aff4e1156fd73ef4ef3b3e4e325c66832461120d9c26c771ab`). ANC and host playback are stopped, output gain is zero and DAC muted; host master remains 50%. No production RTL/tool files changed.
