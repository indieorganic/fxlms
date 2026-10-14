# Design review: Aurras and anc-engine improvements

Date: 2026-10-14  
Reviewed baseline: `c4d7769` (including FXE2 implementation `b79eae7`)  
Scope: combined KR260 RTL, coefficient preparation, host tool, and acoustic validation.

This document proposes changes; it does not implement RTL, rebuild firmware,
change board configuration, or establish additional acoustic results. Priorities
below describe implementation order, not permission to perform lab playback.

## Implementation follow-up

Implementation, interfaces, experimental limits and validation evidence are tracked
in [shared_anc_fxe3.md](shared_anc_fxe3.md). Subsequent FXE2 noise testing achieved
2.59 dB total RMS reduction but only 0.23 dB between tones. FxLMS guard trips exposed
the need to preserve invalid captures before further acoustic comparison.

## 1. Decision and current evidence

Keep Aurras as a fixed feed-forward comparison controller. Improve its coefficient
preparation, explicit gain/polarity contract, and protection before increasing
filter complexity. Use **FXE2**, not the original FXE1 arithmetic, as the baseline
for further anc-engine development. Improve its broadband objective and calibration
only after preserving the demonstrated single-tone behavior.

| Item | Current evidence | What remains unproven |
|---|---|---|
| Aurras, mode 5 | 750-tap Q1.23 fixed FIR, approximately 1502 PL clocks/sample; unit/deadline tests and board transport checks | Useful cancellation from the present coefficient-generation workflow; initial fixed-delay acoustic trials increased overall error RMS |
| FXE1, mode 6 | Q14 update dead zone reproduced using recorded inputs and RTL/C replay | Not the recommended numerical baseline; its original watchdog missed a clipped acoustic trial |
| FXE2, mode 6 | Q24 weights, explicit effective SHAT, configurable mu, independent physical guard; approximately 2059 PL clocks/sample | Broadband stability, repeatability across physical arrangements, and tolerance to calibration error |
| FXE2 acoustic acceptance | At verified 75% host volume: 32.32 dB tone reduction at 200 Hz and 25.29 dB at 500 Hz; total error RMS reductions 11.29/1.98 dB | These two runs do not establish a broadband or all-frequency advantage |

The corrected-volume acceptance was performed on **192.168.2.226**. It is not
validation of kria139's current configuration: the latest status check on
**192.168.1.139** found the older REC2 app loaded. Discover the image ID, UIO nodes,
and matching tool before any future test; do not infer capability from hostname.

The review reran the host configuration test and the Q24 RTL/C reference test.
Both passed; the latter reported a maximum 2059 clocks/sample. No new hardware
validation was performed for this review. Existing board evidence and older
prototype findings are linked in section 9.

## 2. Immediate correctness and integration work

### P1 — Make Aurras output gain and polarity explicit

`kr260_anc_tool.c` currently gives non-identification, non-engine commands the
implicit gain `1 << 23`. Written into the signed 24-bit output-gain register,
this is **−1**, not +1. Aurras already computes `-h*x`; omitting `-g` therefore
reverses the intended anti-noise polarity. This is a confirmed CLI/default issue,
not evidence that the previously explicit-gain lab trials used the wrong sign.

Recommended change:

- Default Aurras commands to silence, consistently with engine commands, or require
  an explicit gain. Reject gains outside the signed Q1.23 range before touching
  hardware. Never encode positive unity as `8388608`; its closest representable
  positive value is `8388607`.
- Print the requested and interpreted signed gain for every controller. Store it
  with the coefficient type, image ID, input gains, limiter, and ramp settings.
- Add CLI tests for omitted gain, positive/negative gain, and out-of-range values.
  Add an integrated FIR/output-stage test with a positive impulse tap: positive
  configured gain must retain the core's negative output sign.

### P1 — Reconcile the operator guides with FXE2

`ANC_ENGINE_COMPARISON.md` and the Aurras build guide still describe the FXE1 XSA
and package destination. The current build script emits the **engine2** XSA.
Their engine command examples also omit the required identification-gain options.
Following the examples with the current tool fails or encourages mismatched bundles.

Mark FXE1 instructions historical and point current usage to the FXE2 contract.
Keep FXE1 and FXE2 bundles separate. Include the image version, bitstream hash,
tool revision, coefficient provenance, and expected configuration in a deployment
manifest. Check examples against CLI parsing with mocked registers; do not require
speaker playback to validate documentation.

### P1 — Share physical protection with Aurras

The new `anc_engine_guard` monitors mode 6 only; its force-mute is gated by engine
mode. Aurras still has the common limiter and transport fault mute, but does not
receive the new baseline-relative error-growth and raw-error protection. A fixed
filter is not automatically acoustically benign: speaker feedback into the
reference mic can create a physical loop even without coefficient adaptation.

Refactor the monitor into a shared live-controller guard with an explicit session
start/end contract. Initially enable it for modes 5 and 6. Preserve legacy FxLMS
behavior until separately validated. Capture a muted baseline, latch a trip,
force the physical DAC to zero, retain diagnostics, and return a distinct failure
code while preserving recordings. Do not merely extend the mode predicate without
checking baseline collection, restart, and mode-switch semantics.

## 3. A single gain, polarity, and timing contract

Define the following linear-model quantities at documented sample boundaries:

- `x_raw`, `d_raw`: synchronized raw reference and ANC-off error microphone samples.
- `P_raw`: reference-to-error transfer, so `d_raw ≈ P_raw*x_raw`.
- `S_phys`: controller-output-to-raw-error transfer at unit output gain, including
  the relevant converter/transport delay at those boundaries.
- `g_r`, `g_e`, `g_y`: live reference, error, and signed DAC gains.
- `g_id`, `g_e_id`: identification DAC and error gains.

Under unchanged physical setup and linear, unlimited operation:

```text
S_id  = g_id * g_e_id * S_phys
S_eff = S_id * (g_y / g_id) * (g_e / g_e_id)
x_core = g_r * x_raw
e_core = g_e * (d_raw + g_y * S_phys * y_core)
```

FXE2 already applies the `S_eff` conversion. Keep that behavior and its provenance;
do not apply the gain factors again in a simulation plant. Limiter activity,
amplifier nonlinearity, movement, or changed transport latency invalidate the
simple scaling assumption.

For Aurras, `y_core = -H*x_core`, so the ideal fixed filter is:

```text
H_ideal = P_raw / (g_r * g_y * S_phys)
        = (g_id * g_e_id / (g_r * g_y)) * P_raw / S_id
```

The current `make_aurras_ir.m` estimates `P_raw/S_id` from raw recordings without
accepting these gain factors. It is correctly scaled only when
`g_r*g_y = g_id*g_e_id`, apart from estimation/regularization errors. The helper
and `predict_aurras_ir.m` should require the same gain manifest as the runtime
rather than silently depending on that equality. Reject zero denominators.
Generate a filter for a declared signed output gain and refuse a mismatched run
unless the filter is explicitly regenerated/rescaled and range-checked.

Record calibrated delay relative to the controller output, not only the analog
DAC reference. An electrical DAC-to-ADC reference measures a different boundary
and includes its own converter path. Use synchronized measurements to account for
that difference. A speaker/microphone recording alone does not supply the exact
unobserved controller-output timestamps.

## 4. Aurras: improve the fixed-filter design before enlarging the core

### P2 — Solve a causal, constrained fitting problem

The current generator computes a regularized frequency-domain ratio, optionally
adds delay, inverse-transforms it, and truncates to 750 taps. This is a useful
prototype but does not guarantee a useful causal controller. The documented
example discarded 96.7% of circular impulse energy at eight samples of delay;
adding 100 samples reduced discarded energy but adds 4.17 ms of controller delay.
That can consume the reference microphone's acoustic preview.

Replace the default workflow with a real, causal FIR optimization over an explicit
band of interest. Using the definitions above, minimize a weighted residual such
as:

```text
J(H) = sum_f W(f) * |P_raw(f) - g_r*g_y*S_phys(f)*H(f)|^2
       + lambda * ||h||^2
```

Constrain tap count, tap range, predicted output peak/RMS, and out-of-band gain.
Choose `W(f)` using source spectrum, coherence, and the intended test band; low
coherence should reduce confidence rather than invite aggressive inverse gain.
Use held-out records to select regularization. Keep any deliberately added delay
explicit and evaluate whether the microphone geometry provides enough preview.
Do not claim that adding digital delay repairs a noncausal cancellation problem.

### P2 — Quantization-aware verification and upload

Quantize the fitted taps, then evaluate the exact RTL accumulation, inversion,
saturation, output gain, limiter, ramp, and measured delay. Check the quantized
range after rounding: a floating-point tap just below +1 can round to `0x800000`,
which is negative in Q1.23. Reject or explicitly saturate this boundary; do not
silently wrap it. Apply the same rule to `make_aurras_delay_ir.m`.

Give fixed-FIR files a manifest distinguishing them from secondary-path SHAT.
Both currently use 750 hexadecimal words, so a filename extension or tap count
alone cannot detect loading the wrong coefficient type. Add a coefficient-bank
checksum/readback for the actual Aurras bank; shared FxLMS SHAT readback alone is
not proof of the alternative bank's contents.

Retain the 750-tap serial core initially. Its 1502-clock schedule has headroom at
100 MHz/24 kHz. Consider more taps or pipelined/partitioned processing only after
measured causal support and validation error show that length is the limitation.
Longer filters do not create missing acoustic preview.

## 5. anc-engine: preserve FXE2 and improve broadband behavior

### P2 — Evaluate the adaptation objective explicitly

FXE2 has already fixed the confirmed Q14 update dead zone by using Q24 weights
and changing the gradient shift consistently. Do not reopen that problem by
trading precision for a larger mu. Preserve the Q14 compatibility regression,
Q24 recorded fixtures, configurable mu, update counters, and weight bounds.

The current update differences both error and filtered reference. This weights
the adaptation objective by `|1-z^-1|^2`, emphasizing high frequencies relative
to the low-frequency ANC band. That is a design tradeoff, not a newly proven bug
or a proven cause of the earlier approximately 11.2 kHz acoustic growth.

Compare three candidates in the fixed-point closed-loop model: current
differencing; matched DC-blocking/band-limiting of error and filtered reference;
and undifferenced adaptation with appropriate DC handling. Apply matched filters
at the update inputs with documented state/latency. Keep the physical output and
independent guard visible; filtering the update must not conceal out-of-band
output growth. Retune normalization and mu for each objective, rather than assuming
the present power estimate or thresholds transfer unchanged.

### P2 — Characterize path uncertainty and adaptation limits

Sweep secondary-path gain, polarity, fractional/integer delay, and frequency
response mismatch around independently measured paths. Begin with modest bounded
perturbations and then locate failure boundaries. Include reference-mic acoustic
feedback, source bursts, weak-reference intervals, and limiter nonlinearity.

Evaluate bounded leakage, adaptation freeze during severe limiting, and
confidence-based mu scheduling as separate options. None should ship merely
because it improves one synthetic tone. Compare convergence time, residual power,
weight norm, update activity, saturation, and guard behavior. Mu zero freezes
updates; it must not be mistaken for a physical output mute.

### P2 — Extend protection verification and observability

The FXE2 guard's current raw-peak, baseline-relative growth, and high-frequency
checks are a useful independent layer. Keep it outside the adaptive algorithm.
Test its behavior with oscillatory acoustic baselines as well as the current
selected synthetic cases: low-SNR baselines, source changes, reference contamination,
simultaneous trip conditions, and trips during mode shutdown/restart.

Specify whether trip reasons accumulate when multiple conditions occur on the
same frame. Prefer one next-state OR calculation rather than competing sequential
assignments. Include the trip frame, limiter-active count, peak physical output,
and maximum error level in the report. Acceptance must measure the detection and
mute delay, including EMA and hold-time latency; the configured hold duration alone
is not the total response time.

Add an optional synchronized trace of core output and post-gain/limiter DAC values
alongside the raw microphones. Current hardware replay matches final diagnostics
and peaks, not recorded per-frame hardware controller outputs. Use a versioned
capture layout or separate bounded debug mode; preserve REC2 compatibility and
prove DMA bandwidth/FIFO behavior before using larger frames in acoustic tests.

## 6. Shared architecture and timing requirements

| Requirement | Proposed acceptance evidence |
|---|---|
| Mode ownership | Top-level RTL tests for idle/live/5/6/WAV transitions, including switches during computation; no lost or misrouted final response |
| Restart and upload | Coefficients and mu retained where specified; histories reset; no stale output; typed bank checksums/readback agree |
| Deadline | Worst-case processing below the existing 4096-cycle timeout and sustainable 24 kHz throughput, including restart and protection paths |
| Clock-domain crossings | Guard reset release, mode activation, fault mute, and frozen telemetry verified across asynchronous clocks; split telemetry read only after stopping |
| Recording | Valid contiguous markers, exact frame count, no overflow/drops, and preserved evidence for guard-tripped captures |
| Compatibility | Bit-exact legacy Phase4 and live SHAT persistence/drain regressions; old images rejected for unsupported commands |
| Build/deploy | Separate candidate bundle, passing setup/hold timing, matching binary/XSA hashes, and on-device aarch64 tool validation |

Do not change timeout thresholds to hide a longer schedule. Optimize or pipeline
processing if a proposed algorithm exceeds the existing budget. Do not assume
isolated core tests exercise the top-level response-selection mux or DAC guard.

## 7. Ordered implementation and lab gates

| Stage | Deliverable | Gate before proceeding |
|---|---|---|
| 1 | CLI polarity/range correction and current FXE2 guides | Argument tests and documented commands agree; explicit silent defaults |
| 2 | Shared calibration/coefficient manifest and corrected Aurras prediction | Gain/polarity/delay unit cases, Q23 boundary cases, held-out causal-fit results |
| 3 | Shared physical guard, typed-bank verification, top-level tests | Injected-fault mute tests, restart/mode coverage, zero legacy regressions |
| 4 | Separate engine objective/normalization candidates | Bit-exact configured oracle and closed-loop robustness comparisons; no unexplained numerical changes |
| 5 | Candidate build and silent board checks | Timing pass, on-device compile, correct version/hash, selftest/clock/Phase4, short and 30-second DMA captures |
| 6 | Bounded single-tone comparison | Fresh calibration, verified host signal and mixer state, no clipping/guard/transport faults, baseline recovery |
| 7 | Three-tone plus band-limited noise comparison | Repeatable valid captures; report total, tonal, and out-of-band effects, not just the best frequency |

For stages 6–7, hold positions, microphone gains, physical amplifier settings,
and host stimulus fixed. Compare controllers under the same physical DAC limits
and measured output constraints, not merely equal integer gain settings. Begin
with the established bounded settings only if the physical setup is unchanged;
otherwise recalibrate at low output first.

Use at least three valid repetitions per stimulus/controller and vary test order
to expose drift. Preserve the host WAV, sink and stream volume, microphone data,
markers, coefficient manifest, actual tool/image identity, and guard diagnostics.
Use equal-duration settled windows before/on/after ANC. Report median and spread,
convergence time, reference-level stability, clipping, guard trips, and the full
error spectrum. Predeclare attenuation and permitted out-of-band-growth targets;
the existing 200/500 Hz results are comparison points, not universal thresholds.
A guard trip is a protection success but invalidates an attenuation claim for the
full requested ANC-on interval.

## 8. Recommended next change

Start with stages 1–3. They correct the known default-polarity/documentation issues
and make subsequent Aurras/engine experiments interpretable and bounded. Then
compare improved causal Aurras fitting against the unchanged FXE2 baseline before
introducing a different engine adaptation objective. Change one algorithmic factor
per comparison so improvement or regression can be attributed to that change.

## 9. Sources within this repository

- [FXE2 implementation and verification](anc_engine_fxe2.md): current engine contract, numerical changes, protection, build and board evidence.
- [FXE1 review and Q24 prototype](anc_engine_port_review.md): historical root-cause evidence; several recommendations are already implemented in FXE2.
- [Corrected-volume FXE2 acceptance](../lab/results/2026-10-14_anc_engine2_75pct/README.md): two-tone hardware results and replay limits.
- [Aurras comparison guide](../lab/guides/AURRAS_COMPARISON.md): current fitting method and historical trials; build instructions need the reconciliation identified above.
- [Engine comparison guide](../lab/guides/ANC_ENGINE_COMPARISON.md): historical FXE1 workflow; not a current FXE2 command reference.
- [One-board capture plan](../lab/guides/ONE_BOARD_LIVE_CAPTURE_TEST_PLAN.md): off/on/off measurement and capture validity requirements.
- [Aurras RTL](../kr260_dma/fpga/rtl/aurras_fixed_fir_core.sv), [engine and guard RTL](../kr260_dma/fpga/rtl/anc_engine_core.sv), [combined top](../kr260_dma/fpga/rtl/kr260_axil_dma_top.sv), and [host tool](../kr260_dma/sw/kr260_anc_tool.c).
- [Aurras fitter](../lab/scripts/host_scripts/make_aurras_ir.m) and [prediction helper](../lab/scripts/host_scripts/predict_aurras_ir.m).
