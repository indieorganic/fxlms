# Reference-only ANC using a fixed feedforward FIR

Proposal, 2026-11-12. No RTL, board configuration or controller coefficients are
changed by this document.

The subsequent [model and RTL implementation](reference_only_fir_implementation.md)
provides the offline fitter, reference-only core, analysis wrapper and replay
tests. Its implementation status is separate from this original proposal.

Use a fixed causal FIR to convert reference-microphone samples directly into
speaker commands. Compute its coefficients offline from measured acoustic data.
During operation, the error microphone records performance only; it does not
update the filter, select a filter, adjust gain or otherwise control the output.

This is the simplest practical candidate for this setup because the runtime
algorithm is one convolution. It removes adaptation arithmetic and convergence
time, but does not remove acoustic delay, incomplete reference predictability or
the need to recalibrate after the geometry changes.

## Signal path and microphone contract

```text
Reference MIC → input scaling → fixed causal FIR → gain/ramp/limiter → ANC speaker

Error MIC ──────────────────────────────────────→ recording/performance analysis
```

For reference sample x[n], the controller computes:

```text
v[n] = sum(w[k] * x[n-k], k = 0 ... L-1)
u[n] = limit(ramp[n] * g * v[n])
```

The coefficients w and operating gain g remain fixed during a trial. The ramp is
a predetermined startup sequence. There is no LMS update, filtered-reference
calculation, online normalization or error-driven supervisor in the proposed
runtime algorithm. Any added DC rejection or band shaping must be included in
the designed transfer function and its latency model.

The error mic is used in two distinct phases:

| Phase | Permitted role |
|---|---|
| Offline design/calibration | Record the target disturbance and identify speaker-to-target response; fit coefficients before deployment. |
| Runtime operation | Record residual noise for independent performance analysis; no influence on the speaker command. |

This proposal interprets “error mic only for performance analysis” as a runtime
requirement, with existing error recordings available for offline design. If the
requirement also prohibits error data during design, the target acoustic-path
model must come from an independent calibration or physical model. The reference
signal alone does not determine the anti-noise required at a separate location.

## Evidence motivating this approach

The [moved-reference experiment](../lab/results/2026-11-12_moved_reference_noise/README.md)
used non-looping 100–5000 Hz noise, independent training/validation seeds, and
fresh acoustic-path calibration. Commit `9d1568e` contains both microphone
positions and their supporting evidence.

| Latest held-out result | Reduction in 180–1000 Hz |
|---|---:|
| Existing FPGA FxLMS, measured | −0.093 dB |
| Normalized floating adaptive model | +0.979 dB |
| Fixed 1050-tap causal controller model | +2.069 dB |

Positive values denote reduction. The adaptive results use the last six seconds
of the adaptive interval. The fixed-controller feasibility result uses a longer
OFF-recording window; it is not an identical-window algorithm benchmark.

The fixed candidate was fitted on training data only and evaluated on the
independent seed. It includes the measured secondary path and one-frame output
scheduling, but neglects speaker-to-reference feedback. It is a feasible-model
candidate, not a proven optimum or a measured hardware result.

Its predicted DAC peak is 0.006957 FS against an approximately 0.007031 FS guard
threshold. This leaves insufficient margin to promote those coefficients
directly. More output regularization and an explicit headroom constraint are
required before a physical trial. The saved `causal_controller.mat` is therefore
design evidence, not a ready-to-load coefficient image.

The new reference/error correlation peak indicates about 20 samples of lead,
versus a secondary impulse peak plus command schedule of 25 samples at 24 kHz.
These peaks are not pure propagation delays or a rigorous causality test. The
measured delay-dependent prediction results still show that controller timing
matters; a fixed filter cannot create unavailable broadband preview.

## Offline coefficient design

1. Keep the source, microphones, ANC speaker and gain settings fixed. Record
   synchronized reference x and target disturbance d with ANC output muted.
   Use non-repeating noise and separate training and validation seeds.
2. Identify the physical speaker-to-target path S from accepted DAC commands
   and error-mic samples. Include the actual controller-to-DAC schedule exactly
   once. Measure speaker leakage into the reference microphone where possible.
3. Fit a causal, finite-length controller W using the training recording:

   ```text
   minimize over w:
       || B * (d + S_total * W * x) ||²
       + lambda_u * || W * x ||²
       + lambda_w * || w ||²

   subject to:
       w[k] = 0 outside k = 0 ... L-1
       predicted DAC peak below a specified headroom bound
   ```

   Here `*` denotes convolution. B weights the initial 180–1000 Hz target band;
   retain checks on the entire captured spectrum so out-of-band amplification
   cannot be hidden. The output penalty discourages excessive speaker effort;
   the coefficient penalty regularizes the inverse problem. The optimization
   convention maps raw reference units to DAC units, with polarity embedded in W.
4. Compare 128, 256, 512, 750 and 1050 taps. Select length, regularization and
   gain using training data and a training-only holdout. Reserve the independent
   validation seed for final evaluation. Choose the shortest candidate that
   preserves useful performance and output margin; no tap count is accepted yet.
5. Quantize the complete implementation, including input/output gain, rounding,
   limiter, ramp and scheduling. Re-evaluate independent recordings, model
   uncertainty and reference feedback before exporting coefficients.

Do not obtain the controller by loading the secondary-path SHAT directly, merely
inverting the reference sample, or performing an unconstrained frequency-domain
division by S. The control filter must compensate the reference-to-target
relationship through the speaker path while remaining causal and bounded.

The first trial should keep the existing 24 kHz sample rate. A 256-tap FIR
requires 6.144 million multiply-accumulates per second; 1050 taps require 25.2
million. A longer sample-by-sample FIR does not inherently add a whole-filter
delay, but its actual compute and DAC scheduling latency must be modeled.

## FPGA implementation

The minimum datapath needs a reference history buffer, coefficient ROM/RAM, one
time-multiplexed MAC, an output scaler and the existing DAC interface. There is
no runtime secondary-path filter or adaptive-weight update engine.

Use a wide accumulator for full-precision products, followed by explicit
rounding and saturation at the output boundary. Check worst-case accumulator
range against the chosen coefficient format and tap count. Select coefficient
scaling from actual fitted values; a useful controller is not guaranteed to fit
directly in Q1.23. Do not silently saturate coefficients during export. Positive
Q1.23 unity must not be encoded as 8388608.

The existing [Aurras fixed-FIR path](../lab/guides/AURRAS_COMPARISON.md) is a reuse
candidate, not a drop-in implementation of the MATLAB candidate. It has 750 taps
and an inversion/gain convention that must be included in coefficient conversion.
A 1050-tap design does not fit that bank without changing the implementation.
Compare its current arithmetic with the proposed wide-accumulator arithmetic
before assuming equivalence. Shorter filters could use zero-padded banks, though
that alone would not reduce the existing core's processing cycle count.

The [FXE3 operational contract](shared_anc_fxe3.md) also matters: Aurras requires
a typed coefficient manifest, and its deployed mode shares a raw-error guard
that can mute the DAC. Thus, existing Aurras has no error-driven adaptation but
is **not strictly independent of the error microphone**. A strict reference-only
implementation needs an explicitly reviewed separate runtime mode/protection
contract. Do not disable or bypass the deployed guard as part of a coefficient
experiment. A guarded reuse trial must be labeled as such rather than claimed
to meet the strict microphone contract.

For the strict design, runtime protections should use controller/DAC magnitude,
reference clipping, transport health and explicit operator stop. Keep the output
limiter, bounded startup ramp and latched mute. Their thresholds and behavior
must be validated independently of error-mic measurements.

## Validation and acceptance

Start with offline and deterministic checks, then a bounded acoustic trial:

1. Verify held-out performance with the quantized filter, actual gains and
   scheduling. Compare with ANC-off and the current fixed-point controller using
   identical scoring windows. Report target-band, overall and out-of-band energy.
2. Check secondary-path variation and speaker-to-reference feedback. A fixed FIR
   is stable by itself, but its speaker output can close an acoustic loop through
   the reference mic. The latest feedback identification is weak, so its fitted
   response is not sufficient evidence of robust closed-loop stability.
3. Replay recorded reference samples through MATLAB and RTL and compare accepted
   DAC commands exactly. With reference input fixed, replace the error stream
   with zeros, noise and recorded data: the strict design must produce identical
   outputs and control state. Exercise independent limiter/mute/transport tests.
4. Run short, reduced-output physical trials before the nominal setting. Record
   reference, error and accepted DAC synchronously. The error mic remains an
   observer; do not use its result for online coefficient or gain changes.
5. Repeat independent non-looping noise trials in rotating OFF/ON order. Require
   repeatable positive target-band reduction, bounded out-of-band growth, no
   clipping or guard trips, valid capture markers and adequate output headroom
   before declaring acoustic acceptance. Report failed trials as invalid, not
   as attenuation measurements.

Changing geometry, transducers, gains or implementation delay invalidates the
coefficient calibration until checked again. The fixed controller targets the
calibrated acoustic location; attenuation at that location does not establish
attenuation throughout the room.

## Proposed next deliverable

An offline MATLAB fitter and coefficient exporter should produce a selected tap
count, floating and integer coefficients, explicit scaling/polarity/scheduling
metadata, a runtime manifest, held-out metrics and deterministic replay vectors.
Use the latest moved-reference recordings as the starting dataset. Select a
candidate with margin before modifying RTL or running it acoustically.

For background on fixed-filter feedforward ANC, see the
[IEICE fixed-filter ANC study](https://globals.ieice.org/en_transactions/fundamentals/10.1587/transfun.2024EAL2007/_f).
The numerical expectations in this proposal come from this repository's measured
data and simulations, not that paper.
