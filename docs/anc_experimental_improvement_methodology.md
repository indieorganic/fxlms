# Experimental methodology for improving ANC

Date: 2026-10-14  
Status: Proposal; experiments have not yet been executed under this plan.

## Objective and baseline

Identify what limits cancellation, then change one part of the controller at a
time. The immediate objective is **reducing broadband noise without losing tonal
performance**.

The latest rotating-order synthetic mixed-noise comparison provides the baseline:

| Core | Median total RMS reduction | Median non-tone noise change |
|---|---:|---:|
| anc-engine | 5.72 dB | 0.80 dB louder |
| FxLMS | 4.69 dB | 0.77 dB louder |
| Aurras | 1.81 dB | 0.60 dB louder |

Each result summarizes three valid runs. The non-tone metric covers 180–1000 Hz
excluding the injected 300/440/600 Hz tones within ±5 Hz. These results establish
tonal benefit, not broadband cancellation. See the
[comparison report](../lab/results/2026-10-14_three_core_noise_repeat/README.md)
and [FXE3 interface and workflow](shared_anc_fxe3.md).

## 1. Establish a repeatable baseline

Keep microphone positions, speaker positions, physical volume, sample rate and
gains fixed. Photograph and measure the arrangement. Record the board image,
tool revision, controller mode, sample rate, input/output gains, limiter,
adaptation settings and coefficient-file hashes for every run.

For each condition:

- Capture 3 seconds ANC off, 24 seconds ANC on, and 3 seconds ANC off.
- Run each core three times, rotating the order.
- Save both raw microphone channels, ANC markers, configuration, coefficients
  and fault/status reports.
- Reject clipped captures, transport failures and guard trips from attenuation
  comparisons; retain them as failed experiments.
- Measure baseline drift between the two ANC-off periods.
- Apply the established host volume after opening playback and monitor it
  throughout capture; stream startup can change the mixer setting.

Use three separate stimuli:

| Stimulus | Purpose |
|---|---|
| Individual tones: 200, 500, 800 Hz | Verify polarity, phase and convergence |
| Broadband noise: 180–1000 Hz, without tones | Measure actual broadband cancellation |
| Existing mixed-noise pattern | Preserve comparison with previous results |

Use different noise realizations for tuning and final evaluation. Preserve the
WAVs, random seeds and hashes. Use equal-length settled analysis windows and
keep the window definitions fixed across comparisons.

## 2. Check whether the reference provides enough information

With ANC off, play broadband noise and measure:

- Reference/error cross-correlation and relative delay.
- Frequency-dependent coherence.
- Microphone noise floors and clipping margin.

Measure the secondary path from cancellation output to the error microphone.
Account for converter and processing delay at explicitly documented signal
boundaries; do not count delay twice if it is already included in the measured
path.

The question is whether the reference microphone detects the disturbance early
enough for the FPGA and cancellation speaker to act. Repeat at three measured
reference-microphone positions nearer the noise source. Keep the error
microphone and both speakers fixed while moving the reference microphone.

Low coherence or insufficient preview can limit broadband cancellation even
when tones cancel well. Cross-correlation gives an initial delay estimate;
inspect frequency-dependent behavior as well, since room reflections can make a
single peak misleading.

**Decision:** choose the geometry before tuning the algorithm. Gains can correct
level differences; they cannot create preview or coherence.

## 3. Validate secondary-path identification independently

Perform three path identifications at identical settings. Compare impulse
responses and frequency responses for repeatability.

Then play a different probe through the cancellation speaker and compare the
predicted and measured error-microphone responses, including gain and phase
disagreement across 180–1000 Hz. Keep the probe within the established linear
output range. Include all gains and signal boundaries in the prediction.

Also measure cancellation-speaker leakage into the reference microphone.
Repeat that measurement for each reference position considered in step 2.

**Decision:** investigate inconsistent identification, timing or feedback before
changing adaptation. A controller trained against the wrong path can adapt in
the wrong direction. Set repeatability tolerances using measurement variability
before selecting an algorithm candidate.

## 4. Separate filter capability from adaptation problems

Add a controlled **adapt → freeze coefficients → continue playback** experiment.
Freezing must stop coefficient updates while preserving filtering, signal
history and output timing. Treat this as a new control feature requiring
verification if the current tool/core does not support it.

| Observation | Investigation |
|---|---|
| Cancellation improves after freezing | Adaptation noise or excessive step size |
| Frozen filter also performs poorly | Learned filter, path model, delay or achievable cancellation |
| Performance deteriorates after a noise/path change | Tracking speed or model robustness |
| Output repeatedly reaches the limiter | Output constraint and adaptation interaction |

These observations guide follow-up experiments; they do not by themselves prove
a root cause. Compare repeated active/frozen trials on the same stimulus.

## 5. Tune existing cores before adding another

Start with anc-engine, the strongest mixed-noise baseline in the latest test.
Keep FxLMS as the control.

### First experiment: step size

Test ¼×, ½×, 1× and 2× the current step size, within supported limits. Record
the exact representable value and reject out-of-range settings rather than
silently clipping them. The previous engine setting was mu = 24576 Q15; verify
the tool's accepted range before choosing the upper point.

Measure both time to reach useful cancellation and final residual noise after
convergence. Select settings using broadband performance and stability, not
only total mixed-noise RMS. Keep gain, filter length and path coefficients fixed
through this sweep.

### Subsequent changes, tested individually

| Change | Hypothesis |
|---|---|
| Small coefficient leakage | Reduces coefficient drift and excess residual noise |
| Freeze/reduce adaptation during limiting | Avoids learning from distorted actuator output |
| Matched DC/band filtering in the adaptation path | Prevents irrelevant frequencies from dominating adaptation |
| Controller length | Determines whether more taps improve cancellation or slow learning |
| Normalized adaptation with a power floor | Improves behavior when reference level changes |
| Reference-feedback compensation | Helps when cancellation sound contaminates the reference |

Give each change its own build/configuration identifier. Verify the numerical
behavior, reset/history handling and processing deadline before acoustic use.
For shipped RTL/tool changes, include simulation and real aarch64 validation.
After individual gains are established, test combinations. Do not assume a
combination retains the stability of its individual changes.

## 6. Test robustness before accepting an improvement

For the best candidate, repeat with:

- Noise level changes of ±6 dB, within verified unclipped input levels.
- A 300→600 Hz transition.
- Brief broadband bursts.
- A small, measured microphone displacement.
- A fresh secondary-path identification.

Keep output limits and automatic mute protection active. FXE3 provides shared
raw-error guards for Aurras/engine; FxLMS currently uses the external DAC
peak/timeout guard and post-capture raw-error checks. Record this protection
difference when comparing failure behavior.

Treat failures as results. Do not discard them and report only successful runs.
Separate tests of stale-path robustness from tests with fresh identification.

## 7. Define acceptance before running the tests

Suggested initial gates:

- At least 1 dB median improvement over the baseline on broadband-only noise,
  repeated across independent noise realizations.
- No more than 1 dB loss of tonal attenuation.
- No more than 1 dB growth above the target band. Define and freeze the scored
  band before testing; include 1–4 kHz as well as the existing 4–12 kHz check.
- No clipping, faults, guard trips or sustained limiting. Report all limiter
  events even when they do not cause rejection.
- Repeatable results across at least three runs; expand testing if the apparent
  improvement is comparable to baseline drift.

Report total RMS, target-band RMS, non-tone residual, convergence time, output
RMS/peak and limiting events separately. Include median and range, the number
of valid/failed trials, and the ANC-off recovery drift. Keep absolute residual
levels alongside attenuation ratios so near-noise-floor ratios are not mistaken
for meaningful improvement.

## First experiment and deliverables

**First run ANC-off broadband measurements at three reference-microphone
positions, followed by independent secondary-path validation.** Use those
results to prioritize acoustic preview/calibration or controller adaptation.
Once those checks pass, proceed to the anc-engine step-size sweep.

Each experiment should produce a new dated results directory containing:

1. Setup photograph/measurements, hypothesis and predeclared pass criteria.
2. Reproduction script, configuration, source/image identifiers and input hashes.
3. Raw recordings, markers, coefficients and complete status/fault reports.
4. Analysis script, plots, per-run metrics and a short conclusion.
5. A decision: retain the baseline, investigate a specific limitation, or advance
   a candidate to the next stage.

Commit experimental results only when requested by the user.
