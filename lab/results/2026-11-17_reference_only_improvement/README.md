# Pooled reference only FIR design comparison

The improvement-plan workflow is implemented and verified, but **none of the
12 new filters passed the predeclared selection gates**. Retain the existing
reference-only controller. No new coefficients were deployed and no improved
acoustic attenuation is claimed.

## Model results

The two selection recordings were newly captured, non-repeating Gaussian noise
at 180–1000 Hz and 180–400 Hz. These figures are quantized closed-loop MATLAB
predictions, not measured ANC attenuation.

| Filter | Fresh 180–1000 Hz noise | Fresh 180–400 Hz noise |
|---|---:|---:|
| Frozen baseline | 1.024 dB | 1.399 dB |
| Strongest pooled radial fit | 0.841 dB | 1.750 dB |
| Strongest constrained fit | 0.558 dB | 1.360 dB |
| Strongest constrained zero DC fit | 0.500 dB | 1.284 dB |

All values are error-mic reduction measured within 180–1000 Hz after discarding
the first two simulation seconds. Each row is the family member with highest
mean score across the two selection recordings. The strongest pooled filter's
mean improvement is only about 0.084 dB, and its broader-band result regresses.
The low-frequency constraints in this tested grid reduce useful cancellation;
they are not a proven improvement. Do not retune this grid against these same
selection recordings and then call them independent final validation.

The frozen policy requires at least 0.5 dB mean band improvement, no band
regression on either selection record, and no more than 0.2 dB overall or
out-of-band regression. `comparison.json` preserves all candidates, training
scores, selection scores, solver status and path-sensitivity results.

## Implementation

`matlab/design_reference_only_fir_improved.m` fits a common 256-tap FIR across
four historical records: fresh broadband-noise training data, airplane, city
and factory-fan recordings. Record contributions are normalized by disturbance
variance, and both measured secondary-path repeats contribute equally. The
training objective uses the one-frame command schedule and a linear plant
approximation; selection uses the integer controller and closed-loop feedback.

The fixed grid compares two output-effort penalties, two frequency objectives
and three methods: radial scaling, constrained fitting, and constrained fitting
with an exact zero-DC condition. The quadratic program includes:

- Inscribed eight-facet constraints on complex feedback frequency responses.
- An explicit controller-magnitude constraint of 0.02 at 0:8:80 Hz.
- Optional zero-sum coefficients imposed during fitting.
- Signed coefficient bounds and iterative time-domain peak constraints.
- Feedback-grid refinement followed by a continuous-frequency bound consisting
  of FFT peak magnitude plus a derivative allowance. A grid-only pass is not
  sufficient. Quantized coefficients are independently rechecked.

The runtime contract is unchanged: 24 kHz, 256 signed 24-bit coefficients with
an explicit fractional-bit count, ramp 64/65536, limiter 65536, pre-limiter guard
58982, modeled design peak 0.0035 FS, and calibrated feedback bound 0.35.
Error-microphone data never enter the runtime FIR calculation.

`split.json` was written before fitting and fresh selection acquisition.
`input_hashes.json` binds all recording contents, split definitions and paths.
Repeated historical source clips remain development data. Final acceptance
requires new content/seeds and a later independent session; it was not attempted
because the selection and feedback-confidence gates failed.

## Fresh measurements and model confidence

`../2026-11-17_reference_only_paths/` contains seven 24-second probe captures:
two full-level secondary-path runs, one half-level run, and four reference-path
runs. Each fit uses seconds 5–25. The first two reference fits are averaged;
the third and fourth runs validate that estimate.

The secondary peak remains at 24 samples, and the independent repeat differs
by about 1.98% in FIR norm. Reference-path averaging did not establish an
adequate model: held-out R² is 0.00259/0.00166, band prediction SNR is only
0.043/0.028 dB, and FIR relative differences are about 84%. These fail the stated
confidence thresholds (R² >= 0.2, band SNR >= 3 dB, relative difference <= 0.5).
Small-gain bounds for these measured FIRs therefore do not certify physical
feedback stability. No threshold was relaxed.

The fresh host selection captures used 50% master volume and 0.04 FS PCM peak,
with reference/error gains 1.0/0.5. Raw captures had no clipping or transport
faults. The original drain image was restored after measurement; output is
muted and calibrated input gains retained. See the path directory's restoration
and final-status evidence.

## Verification and diagnostic artifact

`candidate.hex` is a **diagnostic export**, not an accepted replacement. It is
the strongest pooled radial filter, with fraction 29 and SHA-256
`3a3452d47933ace8d3f9647b96bd5b977b4703f3fd8420220c0eae3e2e428348`.
Its manifest explicitly sets selection acceptance, deployment permission and
hardware acoustic acceptance to false.

- MATLAB self-tests pass for objective sign/frame origin, polygon geometry,
  continuous-frequency certification, zero-DC enforcement and temporal peak cuts.
- Independent Python checks pass for data-group separation, hashes, coefficient
  format, feedback bounds, training peaks and every candidate's selection decision.
- The diagnostic candidate's worst supplied-model feedback bound is 0.335095;
  its quantized training peak is 0.0013698 FS.
- Exact RTL/MATLAB replay passes for 48,000 samples, 532 cycles per sample,
  with zero, recorded, and random/rail-valued error streams.
- Secondary gain ±10%, delay ±1 sample, secondary repeat, reference repeats and
  doubled modeled feedback cause no limiter, guard, reference-clipping or
  modeled error-clipping events for the diagnostic candidate on selection data.

These checks verify implementation and modeled behavior, not physical ANC
acceptance. The next unresolved measurement issue is reference-feedback model
quality; further filter experiments also need new selection data to avoid
turning these inspected recordings into an informal training set.

## Reproduction

From the repository root, run the solver self-test:

```bash
/home/harry/bin/matlab -batch "addpath('matlab'); design_reference_only_fir_improved('selftest')"
```

For a repeat design computation, create a new output directory and copy
`split.json` into it, preserving its repository-relative input paths. Pass that
directory to `design_reference_only_fir_improved`. The function refuses to
replace an existing comparison. It requires MATLAB Optimization Toolbox. It reuses the existing integer MEX
or compiles `reference_only_fir_mex.c` into the output directory when needed.

For the retained diagnostic artifact:

```bash
/usr/bin/python3 lab/results/2026-11-17_reference_only_improvement/validate_candidate.py
bash lab/results/2026-11-17_reference_only_improvement/run_replay.sh
```

`prepare_split.py` records the split and policy, `capture_selection.py` acquires
fresh host-only recordings, and `../2026-11-17_reference_only_paths/analyze_paths.py`
fits and validates the synchronized paths. Acquisition changes board state and
must finish with restoration; offline analysis does not access hardware.
