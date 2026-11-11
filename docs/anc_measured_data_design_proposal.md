# ANC design methodology using measured acoustic data

Proposed methodology, 2026-11-11.

Establish what the physical setup can cancel before selecting and tuning an ANC
algorithm. Use measured acoustic paths, constrained simulation, independent
validation recordings, and bounded hardware trials to separate algorithm
limitations from measurement, geometry, and output-headroom limitations.

## Starting evidence

The current experiment produced a repeatable reference-to-error primary model,
but the two microphone signals are nearly identical and show zero measured
reference lead. The secondary model's peak response is approximately 25 samples
later at 24 kHz, including an assumed one-sample command delay. Peak-response
separation is not a calibrated end-to-end latency measurement.

The latest floating-point prototype improved modeled overall RMS but did not
improve fresh white noise in 180–1000 Hz. Neither model accuracy nor an overall
RMS improvement establishes broadband acoustic cancellation. Channel independence,
feedback, and causality are therefore the first design questions.

These observations summarize the local November 11 experiment. Its recordings
and simulation artifacts are separate from this proposal; this document does not
promote the prototype to a hardware-validated design.

## Development stages

| Stage | Method using real data | Deliverable and decision |
|---|---|---|
| 1. Verify measurement channels | Excite each microphone separately. Record silence, host speaker only, and ANC speaker only. Check cross-channel response, clipping, and gain stability. | Confirm two independent inputs and their roles before interpreting cancellation. |
| 2. Identify the complete acoustic system | Use separate broadband probes to estimate host-to-reference, host-to-error, ANC-speaker-to-error, and ANC-speaker-to-reference paths. Repeat measurements and reserve independent recordings for validation. | Primary, secondary, and feedback models with measured uncertainty. Absolute delays require synchronized playback and capture. |
| 3. Measure achievable cancellation | Fit an offline causal, output-constrained Wiener controller that includes measured secondary-path delay. Compare it with a noncausal diagnostic bound. | Separate limits caused by geometry, available speaker output, and adaptive convergence. The noncausal bound is not an implementable controller. |
| 4. Select the controller architecture | Compare conventional FxLMS, feedback-compensated normalized FxLMS, and a tonal controller on the same recordings. | Choose broadband feedforward control only where reference advance and coherence support it. Otherwise prioritize predictable tonal components or change placement. |
| 5. Tune on training data | Optimize band-specific residual energy, output effort, convergence time, and stability. Include measured path variation, gain error, feedback, and saturation. | A bounded parameter region, rather than one favorable gain setting. |
| 6. Validate without retuning | Freeze parameters. Test fresh recordings, all five WAV sources, and repeated sessions. Report error level, reference changes, output demand, and protection events separately. | Evidence of repeatable benefit beyond recording-to-recording variation. |
| 7. Implement and verify | Quantize the selected design, compare MATLAB/C/RTL sample by sample, and conduct bounded live trials with unchanged guards. | Hardware acceptance based on acoustic results as well as numerical correctness. |

## Acoustic model and data contract

Model both disturbance propagation and actuator feedback. Let `v` be the host
noise source, `u` the physical ANC DAC command, `x` the reference-mic signal, and
`e` the error-mic signal. A useful identification model is:

```text
x = Href * v + F * u + reference background
 e = Herr * v + S * u + error background
```

Here `S` is the secondary path and `F` is the speaker-to-reference feedback path.
The relative primary model `P`, estimated with ANC off, predicts the disturbance
at the error microphone from the reference recording. It is useful only over
frequency regions where prediction and causal timing are supported by the data.
Do not assume that `P` is a stable causal inverse of `Href` multiplied by `Herr`.

Retain raw synchronized microphone recordings, exact probe WAVs, sample rates,
channel assignments, volume and gain settings, path-model scaling, timing
information, capture validity, and protection logs. Record physical changes to
microphones, speakers, wiring, and amplifier settings. Check probe-to-background
ratio and model repeatability before interpreting transfer estimates as isolated
acoustic paths.

Separate training, parameter-selection, and final-test recordings. Reserve a new
final test after algorithm architecture and parameters are frozen. A recording
used to diagnose or revise the design is development data, not an untouched test.

## Proposed controller candidate

Evaluate a controller combining:

- Feedback compensation to reduce ANC-speaker contamination of the reference.
- Band-weighted normalized FxLMS, adapting only where measurements support useful
  cancellation.
- Bounded adaptation and anti-windup, with leakage and explicit output limits.
- Optional tonal tracking for predictable components when broadband causality is
  poor.

Treat each feature as a hypothesis. Use ablation comparisons to distinguish the
benefit of normalization, feedback compensation, step-size limits, and tonal
prediction. Include uncertainty in both secondary and feedback models; testing
only with the same exact model used by the controller is insufficient.

The initial prototype is a simulation candidate. A floating-point baseline is
not a substitute for a bit-exact model of the deployed FPGA implementation.

## Performance and acceptance

The objective is repeatable reduction at the error location under fixed noise
excitation. Predeclare frequency bands, scoring windows, output constraints,
convergence limits, and permissible out-of-band growth before comparing
controllers. Assess overall RMS and band-specific energy separately.

Use matched noise-only and ANC trials, rotating controller order and repeating
conditions. Report reference-mic changes alongside error-mic changes. Identical
changes at both microphones do not by themselves establish cancellation;
reference normalization is also not independent proof when speaker feedback
can affect the reference.

Retain failed captures as diagnostics, but exclude clipping, guard trips,
transport faults, invalid markers, and volume deviations from accepted
attenuation results. Do not relax protection thresholds to obtain a favorable
score. A stronger digital input gain cannot repair analog or ADC clipping.

Simulation results must survive held-out data and measured model variations
before fixed-point implementation. Successful RTL verification must then be
followed by acoustic acceptance; neither establishes the other.

## Recommended next experiment

Verify the microphones independently, then measure the four acoustic paths with
synchronized timing. Use those measurements to choose between broadband FxLMS,
a tonal or hybrid controller, and a geometry change. Do not begin another gain
search until the measurement channels and available reference advance are
understood.
