# Reference only ANC improvement plan

Date: 2026-11-17. Status: proposed offline design experiment.

Improve the fixed FIR coefficient design using several recordings and explicit
frequency constraints. Keep the reference-only runtime architecture: the error
microphone supplies offline design and evaluation data, but never controls live
coefficient updates, gain selection or muting.

Start with the existing 256-tap core. The evidence favors improving the acoustic
fit and its constraints before adding taps, precision or runtime adaptation.
This plan extends the [original proposal](reference_only_fixed_fir_anc_proposal.md)
and [implementation](reference_only_fir_implementation.md).

## Evidence and current limitations

The November 13 board experiment completed three paired OFF/ON repetitions for
each of four real-noise clips. Positive values below mean error-microphone
reduction, measured over seconds 5–26 of each capture.

| Noise | Median 180–1000 Hz reduction | Range | Median overall reduction |
|---|---:|---:|---:|
| Airplane interior | 1.45 dB | 0.92–1.65 dB | 0.63 dB |
| City noise | 1.58 dB | 0.81–1.75 dB | 0.52 dB |
| Factory fan | 0.44 dB | 0.42–0.80 dB | −0.07 dB |
| City park | Inconclusive | Reference alignment failed | Not accepted |

All 24 captures passed clipping, guard and transport checks. All 6,912,110
main-test controller outputs matched the MATLAB integer oracle exactly.
The tested maximum DAC output was 6,421 Q23 counts, below the 58,982 guard.
These results establish correct implementation and modest acoustic benefit,
not uniform cancellation across noise types or time segments. City noise's
last-six-second band result ranged from −0.85 to 2.84 dB.
See the [board report](../lab/results/2026-11-12_reference_only_real_noise/README.md)
and [per-pair metrics](../lab/results/2026-11-12_reference_only_real_noise/performance.json).

The original model's floating and quantized no-feedback band predictions are
both approximately 1.383 dB. More arithmetic precision is therefore a low
priority. The selected training candidate has a radial scale of 0.972: the
feedback bound, rather than the DAC peak limit, determines this scale. Some
other candidate filters are scaled more heavily. Spare DAC headroom alone
does not justify increasing controller gain.
See the [model report](../lab/results/2026-11-12_reference_only_fir/model_report.json).

An exploratory analysis of the OFF recordings found the following median
error-power-weighted reference/error coherence in the target band:

| Noise | Coherence at 180–1000 Hz |
|---|---:|
| Airplane interior | 0.632 |
| City noise | 0.458 |
| City park | 0.253 |
| Factory fan | 0.679 |

Coherence is generally stronger at 180–400 Hz and weak above 1 kHz in these
recordings. Factory fan's substantial coherence and small measured benefit
make it a useful diagnostic case for controller fit and causal prediction.
Finite-record coherence does not account for the controller's required preview,
secondary-path delay, feedback or output constraints; it is not an achievable
attenuation guarantee. These previously inspected recordings are exploratory
data, not an untouched final test set.
See [spectral analysis](../lab/results/2026-11-17_reference_only_review/review.json).

## Rejected DC removal shortcut

For the existing coefficients, both measured feedback models have their largest
sampled loop magnitude at DC. The repeat model has a sampled peak of 0.3052;
the continuous-frequency bound adds a derivative allowance of 0.0448, reaching
the configured 0.35 limit. The feedback estimate itself remains weak, so these
bounds constrain the supplied models rather than every possible physical path.

Simply subtracting the coefficient mean, then enforcing an exact zero integer
sum, did not solve this problem. At unchanged nominal scale, the modified
filter moved the peak to approximately 64 Hz and raised the worst feedback
bound to 0.5885. It failed the existing 0.35 constraint.

A gain sweep selected 0.59 for that modified shape using the original training
holdout. The resulting bound was 0.3472, but performance on the reused validation
recording was worse:

| Model | 180–1000 Hz reduction | Overall reduction |
|---|---:|---:|
| Existing fixed FIR | 1.389 dB | 1.072 dB |
| Mean-subtracted FIR at allowed gain | 0.810 dB | 0.827 dB |

Reject this shortcut. Low-frequency suppression must be designed together with
the cancellation filter and feedback constraints. A zero-sum constraint can be
tested during fitting; it should not be imposed afterward and assumed beneficial.
See [simulation results](../lab/results/2026-11-17_reference_only_review/dc_review.json)
and [MATLAB reproduction](../lab/results/2026-11-17_reference_only_review/check_dc.m).

## Proposed coefficient design

Fit one causal FIR jointly across several reference/disturbance recordings.
For each record, predict the residual using its reference input, disturbance
and calibrated secondary path, including the existing one-frame command
schedule. Minimize a weighted residual-power objective with output-effort and
coefficient regularization. Normalize record weights so a loud recording does
not dominate all quieter cases.

Compare the current fit-then-scale baseline with a constrained design that:

- Includes feedback limits for both measured reference-feedback paths directly
  in optimization, followed by continuous-frequency bound verification.
- Tests suppression below the useful cancellation band, including an optional
  zero-DC constraint, while preserving useful in-band phase response.
- Uses training-derived frequency weights to emphasize predictable components,
  initially comparing the current band weighting with greater emphasis on
  180–400 Hz. Retain penalties for worsening other frequencies.
- Preserves the existing output-effort limits and evaluates the quantized
  controller in closed loop, including reference feedback.

Do not select frequency weights from the final test results. Optimize across
path repeats and check gain/delay sensitivity so a good fit to one path estimate
does not conceal poor behavior on another. A frequency-grid constraint alone
is insufficient: verify between-bin behavior after fitting and quantization.

Keep the initial candidate at 256 taps, 24 kHz, with signed 24-bit coefficients
and a declared fractional-bit count. Retain ramp step 64/65536, the 65,536 Q23
limiter, 58,982 pre-limiter guard, 0.0035 FS modeled design peak allowance and
0.35 calibrated feedback bound. Sign and operating gain remain folded into the
coefficients. Do not add a second output gain or an unmodeled scheduling delay.
Only explore longer filters if held-out results justify their cost.

## Measurement and validation sequence

1. **Improve feedback-path evidence.** Repeat synchronized speaker-to-reference
   measurements with longer observation and averaging, checking repeatability,
   background contamination and input/output alignment. Keep probe levels within
   measured headroom. The November 17 level calibration confirms speaker-to-error
   response but does not validate a precise reference-feedback model. Do not relax
   the feedback constraint to compensate for an unreliable estimate.
2. **Define data splits before fitting.** Use several recordings for fitting and
   separate recordings for candidate selection. Reserve newly captured noise
   segments and an independent session for final assessment. Avoid splitting
   repeated copies of the same source segment across training and final tests.
3. **Compare designs offline.** Evaluate the existing filter, a pooled-data fit,
   and a pooled constrained fit. Keep the guard thresholds fixed. Report results
   by noise, frequency band and time segment, including increases in error energy.
4. **Freeze the selected candidate.** Export coefficients and their manifest,
   recheck quantized feedback bounds, peak output, clipping and path sensitivity,
   then verify exact RTL/MATLAB replay and error-input independence.
5. **Run a paired physical comparison.** Compare the frozen baseline and candidate
   under matched calibration and levels. Use at least three rotating-order
   repetitions per source, valid OFF references and the existing guards. Preserve
   failures as diagnostics and exclude unreliable alignment from attenuation claims.

The candidate should improve held-out band performance across airplane, city
and fan recordings without a repeatable overall or out-of-band regression.
Judge improvement against observed repeat variability, not a single favorable
segment. Define the practical improvement margin before examining the final
test set. A digital replay pass is required but cannot substitute for acoustic
acceptance. Park remains inconclusive until its alignment and reference quality
support a defensible comparison.

## Expected implementation impact

A successful 256-tap redesign should require new coefficients and manifests,
not a new runtime algorithm. The error microphone remains outside the control
calculation. RTL changes are justified only if the selected design requires a
different supported interface or arithmetic contract, followed by new replay
and board verification.

The immediate deliverable is a reproducible MATLAB design comparison with fixed
data splits, quantified constraints and frozen candidate artifacts. No improved
controller has yet passed this plan's final acoustic acceptance criteria.

## Implementation outcome on 2026 11 17

The offline workflow is implemented in
[`design_reference_only_fir_improved.m`](../matlab/design_reference_only_fir_improved.m).
It compares the baseline and twelve pooled/constrained variants using frozen
splits, fresh selection recordings and repeated synchronized path measurements.
The [experiment report](../lab/results/2026-11-17_reference_only_improvement/README.md)
records results and reproduction commands.

No variant passed the predeclared improvement gates. The best pooled radial
fit improved the low-band selection case but regressed on the broader-band
case; constrained candidates also underperformed. Reference-feedback averaging
still failed its confidence gates. The baseline remains selected, and no new
coefficients were deployed. The diagnostic export passed solver self-tests,
independent artifact checks and 48,000-sample bit-exact RTL replay. Independent
final acoustic acceptance remains conditional on obtaining a qualifying design
and adequate feedback-path evidence.
