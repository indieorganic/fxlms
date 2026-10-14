# anc-engine port review and improvement prototype

Review date: 2026-10-14. Target: FXE1 `anc_engine_core.sv`, 1024/750 taps,
24 kHz, plus the 200–1000 Hz three-core sweep. Evidence and executable
experiments: `lab/results/2026-10-14_anc_engine_review/`.

## Conclusion

The port can plausibly become useful. Its near-zero tone-sweep output has a
confirmed numerical cause: most adaptive weight increments round to zero.
An isolated Q24-weight prototype removes that dead zone without increasing
the nominal adaptation step or changing the 2059-clock sample schedule.
It passes recorded-input RTL/C comparison and cancels tones in a modeled
closed loop. **It has not been synthesized, deployed or acoustically validated.**

The first implementation change should preserve fractional weight updates.
Do not treat higher DAC gain alone as the fix. Before an audible prototype
trial, correct/verify the effective secondary path and replace protection
assumptions that are invalid for two microphones with different acoustic gains.

## Findings, in priority order

### 1. Q14 weight increments have a confirmed dead zone

The deployed update is:

```text
prod = error_difference_Q15 * filtered_reference_difference_Q15
dw = round(prod * 24576 / 2^(34 + norm_shift))
weight_Q14 -= dw
```

At the measured low filtered-reference powers, normalization reaches its
maximum permitted boost, `norm_shift=-3`. A positive nonzero weight update
then requires `prod >= 43691`. Many realistic input products never reach
that threshold. The reduction in mu used for the longer filter was combined
with rounding every individual increment to Q14; sub-LSB contributions are
discarded rather than accumulated.

Recorded-input replay includes the actual 0.5 mic gains, Q23-to-Q15 conversion,
750 measured SHAT coefficients and hardware ANC frame interval. Each tone
contains approximately 288,006 samples and 295 million candidate tap updates.

| Tone | Nonzero Q14 updates in replay | Peak core output, Q15 counts |
|---:|---:|---:|
| 200 Hz | 0 | 0 |
| 300 Hz | 0 | 0 |
| 400 Hz | 0 | 0 |
| 500 Hz | 0 | 0 |
| 600 Hz | 1 | 0 |
| 700 Hz | 0 | 0 |
| 800 Hz | 9 | 0 |
| 900 Hz | 0 | 0 |
| 1000 Hz | 145 | 5 |

At 200 Hz the largest `|prod|` is 30,340, below the smallest threshold.
The deployed C replay's eleven final telemetry values and sample counts
match the board exactly at all nine frequencies. Its peak output also
explains the measured DAC peaks: zero at 200–900 Hz and 20 Q23 counts at
1000 Hz after the +0.015625 output gain (`5 * 256 / 64 = 20`). This is not
just an inference from a zero-output plot.

A 24,000-sample, actual-input RTL test independently reproduced zero output
and zero weights in the deployed core. Every output, all twelve per-frame
debug words, and all final weights matched the configured C implementation.

### 2. Cross-microphone supervisor resets are inappropriate as a convergence test

The upstream supervisor clears weights after one second of `e_pow > x_pow`
while reference power exceeds its floor. An error mic can naturally have a
larger acoustic gain than the reference mic with ANC off. That comparison
does not demonstrate divergence or lack of improvement at the error position.

The hardware sweep contains **10 supervisor resets at 300 Hz, 11 at 700 Hz,
and 2 at 900 Hz**, despite zero DAC output at those frequencies. Replay
reproduces these counts exactly. The original sweep README incorrectly said
all supervisor counts were zero; it has been corrected. Other tones had zero
supervisor resets.

The reset rule is a separate limitation, but is not the primary cause of
zero output in this sweep: several tones have no resets and still cannot
update. The higher-precision model can converge before the supervisor trips
in the idealized cases tested. Disabling the supervisor in those particular
model cases made no difference, so disabling it alone is not a fix.

Recommended replacement: compare error/reference power ratio against its
ANC-off baseline ratio, include settling time and nonzero actual output,
and retain independent clipping/level protection. Validate external-noise
changes so ordinary changes at either mic do not cause repeated restarts.

### 3. The watchdog missed the previous acoustic failure

The fast/slow watchdog requires `2*y_pow > e_pow` before checking large
error/reference ratios. It compares internal controller output power with
measured error power without accounting for the physical secondary-path
gain, DAC gain, or error-input gain. That gate is not invariant to these gains.

In the preceding failed broadband run, `2*y_pow = 6,694,802` while
`e_pow = 65,585,815`: the ownership gate was false. The capture had 24,846
clipped raw error samples, yet zero watchdog trips. Internal arithmetic
saturation and physical ADC clipping are different measurements.

For a new audible image, add protection independent of this gate: raw-error
clip/peak counters, bounded output, and error-power/high-frequency growth
against an established baseline. Latch the mute and retain diagnostic state.
A watchdog using predicted `S*y` power can supplement this, but an inaccurate
path model must not disable the independent protection. Do not simply remove
the output limits used in the recent sweep.

### 4. SHAT must represent the effective path at the live gains

Identification correlates the unscaled digital probe with the gained error
input. Its coefficients therefore include the identification DAC gain and
the error-input gain. Assuming the physical path and delays remain unchanged:

```text
S_effective = S_identified * (live_output_gain / identification_output_gain)
                           * (live_error_gain / identification_error_gain)
```

The recent engine sweep identified at +0.03125 and ran at +0.015625 with
unchanged error-input gain, so the effective path scale is nominally **0.5**.
The tool uploaded the unscaled identification file. That amplitude mismatch
changes adaptation behavior; wrong polarity or phase can cause divergence.
The model experiments include the 0.5 scale, but this is not an independent
measurement of the physical transfer function or timing.

Add coefficient provenance (probe gain, input gain, sample rate and timing)
and explicit effective-path conversion when preparing engine coefficients.
Verify polarity/phase with a low-level known-output probe. Reject ambiguous
or clipped calibration. The latest SHAT did not vanish in Q15: 747 of 750
taps remain nonzero, so all-zero path quantization is ruled out for this run.

### 5. Differencing makes high-frequency error disproportionately important

The update filters both error and filtered reference with `D(z)=1-z^-1`.
Consequently its frequency weighting is proportional to `|D|^2`. At 24 kHz,
the weighting at 200 Hz is 31.6 dB below Nyquist; at 1 kHz it is 17.7 dB
below Nyquist. This both reduces low-frequency update magnitudes and gives
high-frequency sensor noise/feedback greater influence.

The previous failed acoustic trial was dominated near 11.2 kHz. This weighting
is a relevant concern, **not proof of that trial's root cause**. After the
precision fix, evaluate matched band limiting in both update paths for the
intended ANC band, and explicitly test out-of-band output/error growth.
Do not infer full-band stability from single-tone cancellation alone.

## Implemented review prototype

`anc_engine_q24_prototype.sv` is an isolated generated copy under the review
result directory. Production RTL, tool, deployed bitstream and upstream
vendored files are unchanged.

| Quantity | Deployed | Prototype |
|---|---:|---:|
| Weight storage | signed 32-bit | signed 32-bit |
| Weight fractional bits | 14 | 24 |
| Gradient base shift | 34 | 24 |
| Output FIR shift | 14 | 24 |
| Real weight clamp | ±4 | ±4 |
| Sample latency in RTL test | 2059 clocks | 2059 clocks |

Keeping `weight_fraction_bits + gradient_shift = 48` preserves nominal
real-valued mu. The prototype keeps ten extra fractional bits instead of
raising mu by 1024. Under maximum normalization boost, the positive product
threshold drops from 43,691 to 43. An equivalent design could retain residual
gradient fractions separately, but the existing 32-bit weight storage has
room for Q24 with the ±4 clamp.

For the 24,000-sample 200 Hz RTL replay, Q24 generated 23,744 nonzero outputs
and updated all 1024 weights; peak output was 2501 Q15 counts. It matched C
bit-for-bit for outputs, telemetry and final weights. This demonstrates removal
of the dead zone. It is not a physical attenuation result: the error samples
in recorded-input replay cannot respond to the candidate output.

## Closed-loop model results and limits

The model uses measured SHAT, live/ID gain ratio 0.5, and one additional
sample of causal feedback delay. It includes the previous DAC limiter,
equivalent to ±16384 internal Q15 output counts at the chosen live gain.
The host peak guard is not modeled. Each run lasts 12 seconds; reduction
uses the last two seconds. The model does not independently validate the
identified transfer function, actual loop latency, acoustic feedback to the
reference microphone, or speaker nonlinearities.

With pure tones fitted from the measured ANC-off signals, deployed Q14 gave
zero reduction at all nine frequencies. Q24 gave 17.5–47.6 dB in seven cases;
400/1000 Hz reached zero integer residual in this noise-free model. Those
quantization-floor cases are stored as null dB, not an infinite or 300 dB
attenuation claim. No output saturation, DAC limiting or supervisor trips
occurred in these matched-path Q24 cases.

More useful stress cases repeat the jointly recorded two-second reference/
error baseline, including its hum and noise, through the assumed plant:

| Tone in recorded baseline | Modeled total error RMS reduction, Q24 |
|---:|---:|
| 200 Hz | 9.67 dB |
| 400 Hz | 6.45 dB |
| 600 Hz | 0.50 dB |
| 1000 Hz | 3.25 dB |

All four had zero output saturation, DAC limiting, model error clipping or
supervisor trips. Repeating a finite baseline is still a simulation, not a
new acoustic measurement. Small positive-gain and delay perturbations at
300/500/800 Hz remained convergent in the tested cases. Reversing plant
polarity increased modeled error by 0.54/14.76/3.98 dB respectively. This
limited check does not establish robustness to arbitrary path error.

## Recommended next implementation sequence

1. Integrate configurable Q24 weight precision and preserve nominal mu;
   keep a Q14 compatibility setting. Add the recorded low-level cases to
   regression, together with fractional accumulation, clamps and restart tests.
2. Add per-run counts for nonzero updates, maximum update magnitude, weight
   norm and actual DAC activity. Expose mu independently of numerical precision
   so tuning does not accidentally restore an update dead zone.
3. Make effective-SHAT gain/polarity explicit and verify it at the selected
   live output and mic gains. Preserve the coefficient provenance in recordings.
4. Replace the raw `e_pow > x_pow` convergence reset and add independent
   physical-error protection. Validate external noise bursts and wrong-path
   tests; include high-frequency growth tests before acoustic playback.
5. Synthesize/timing-check a separate image, verify the board tool on aarch64,
   run silent capture/replay, then repeat bounded single-tone trials. Keep the
   current image available for comparison. Broadband comparison comes after
   stable low-level physical cancellation is demonstrated.

This review stops at an isolated, simulated prototype. No new FPGA image was
built or deployed, and no speaker playback was performed for the review.

Implementation follow-up: [FXE2 design and verification](anc_engine_fxe2.md).
The prototype-only scope above describes the review, before implementation.
