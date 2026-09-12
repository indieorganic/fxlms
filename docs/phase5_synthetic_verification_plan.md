# Phase 5 verification with generated noise and impulse responses

## 1. Scope and review status

The initial simulation flow is now implemented; see
[implementation, commands, and acceptance scope](phase5_synthetic_verification.md).
The review and proposed matrix below are preserved as the original plan.

This was a proposed verification method, based on the documentation and RTL
reviewed on 2026-09-11. No hardware pass is claimed by this plan.
The implementation document distinguishes completed simulation gates from
remaining hardware and extended-matrix tests.

The objective is to verify the Phase 5 **serial I2S / CDC / shared-core /
output-stage chain** against a known, self-generated plant, then identify
that plant and use the RTL-learned coefficients for ANC. A Phase 4 FIR test
alone cannot establish this result because it bypasses I2S frame scheduling,
output gain, and the live feedback delay.

Reviewed context:

- `fpga_fxlms_verification_platform_plan.md`: staged platform and exit criteria.
- `phase5_i2s_codec_plan.md`: intended live architecture and real-time budget.
- `zu15mini_fl1010_pmod_i2s2_connection_plan.md`: serial framing and hardware bring-up.
- `phase4_digital_closed_loop_plan.md`: FIR arithmetic and error handshake.
- `two_shared_macs_fxlms_plan.md`: current datapath latency and ID mismatch evidence.
- `design_verification_review.md`: numerical conventions and historical coverage gaps.
- `fpga_phase2_verification.md`: DMA integration and regression expectations.

The Phase 4/5 documents' “Not started” labels are historical: Phase 5 RTL
and `sw/phase5_live_test.c` now exist, with a shared core. Their older
register maps, frame layouts, and commands must not be treated as current
implementation specifications. `sw/README_phase5_live.md` reports prior RTL
verification, but the reviewed tree does not provide a dedicated Phase 5
runner/testbench to reproduce those claims. Preserve those claims as
historical evidence until their tests and logs are recoverable.

## 2. Findings that determine the test order

| Finding in current sources | Verification consequence |
|---|---|
| `fxlms_core_arbiter.sv` ties `start_id`, `probe_in`, and `mic_in` to zero and leaves `id_done` disconnected | Live online ID requires an interface extension; current live tests can only load `shat` |
| `fxlms_live_stream.sv` automatically starts ANC; no probe-to-DAC bypass exists | Add an explicit ID state and probe routing before an end-to-end ID claim |
| Core `id_done` is only cleared; `mic_in` is read later in `ID_ERR` | Define completion and latch the probe/microphone pair; do not wait for the existing `id_done` |
| Two-MAC core needs roughly `5*PATH_LEN + divider + overhead` clocks for ID | At 750 taps this is about 3,820 clocks, exceeding 80 MHz / 24 kHz = 3,333.33 clocks |
| Live FIFO reads are requested while empty, including DAC `rd_en=1`; FIFO reports `rd_en && rd_empty` as underflow | Normal polling can raise faults and force mute; distinguish polling from a missed DAC frame deadline |
| Capture register overwrites an unaccepted beat and `m_tlast` is tied low | Check AXI-stream stability under stalls and actual DMA packet completion before trusting recording |
| Live capture is raw core `y` and latched `e`, before output gain/mute | Serial DAC decoding is the plant input and output-stage oracle |
| Prior ID comparison found 724/750 differing taps, maximum 37 integer LSB | Diagnose this difference; do not silently adopt 37 LSB as a universal tolerance |

The 2,627-cycle ANC figure is historical core evidence, not a complete
Phase 5 latency measurement. Measure acceptance-to-idle and
acceptance-to-DAC-frame separately. Serialization adds feedback delay;
it is not simply more core execution time.

## 3. Verification architecture

Start with a Cadence Xcelium testbench around the production Phase 5 chain.
Use behavioral replacements only for the PS/control bus infrastructure and,
for an initial portable test, the MMCM clock source. Keep the production RX,
TX, FIFOs, arbiter, core, output stage, and relevant routing. Follow with an
integrated top-level/VIP test using the real register and DMA path.

```text
seeded x[n] -> primary FIR P -> d[n] -------+
       |                                   |
       +-> ADC left                        +-> residual -> ADC right
              |                                  ^
         independent I2S ADC transmitter          |
              |                           external synthetic S FIR
       DUT RX -> CDC -> shared core               ^
                          |                       |
                     CDC -> gain/mute -> DUT TX -> independent DAC decoder
```

The ADC bus-functional model drives the actual serial input; the DAC
monitor samples the actual serial output. Implement their bit framing
independently of DUT `i2s_rx`/`i2s_tx`, so a matching TX/RX defect cannot
hide in loopback. Check 24-bit two's-complement samples, two 32-bit slots,
left/right assignment, one-BCLK MSB delay, and zero padding. Use distinct
left/right counters and signed boundary patterns before noise.

Do not use the production `secondary_path_fir.sv` as the only golden plant.
Use an independent integer FIR in the testbench and compare its standalone
impulse response to MATLAB first. A later FPGA plant emulator may reuse RTL,
but it needs its own verification.

## 4. Reproducible generated stimuli

Add a proposed MATLAB entry point `gen_phase5_synthetic_vectors.m`, reusing
the v2 model's Q1.23 helpers and plain FxLMS law. Keep existing regressions
and output directories intact. The existing generator takes Fs/outdir/plot/
normalization arguments; it does not currently accept arbitrary P/S arrays.
Refactor shared arithmetic or introduce a separate configurable model.

Every case records Fs, clocks, tap lengths, integer step sizes, PRNG
algorithm/seeds, sample counts, gain, polarity, delays, and hashes of all
vectors. Export signed-decimal and six-digit hexadecimal Q1.23 files.
Generate files once in MATLAB and have SV consume them; do not assume
MATLAB and simulator random-number generators match.

Suggested fixed seeds: probe 7, reference 19, measurement noise 31; repeat
convergence cases with three additional recorded seeds. Begin with bounded
white noise of peak 0.125, then add band-limited noise and a multitone plus
noise. Broadband excitation is the ID acceptance input; a tone alone does
not identify a general 750-tap path. Add silence, isolated impulses,
alternating sign, full-scale boundaries, and short bursts for transport and
arithmetic tests. Full-scale cases are separate from convergence cases.

Generate the true impulse responses directly, using zero-based tap indices:

| Case | Example response before Q1.23 quantization | Purpose |
|---|---|---|
| S0 | all zeros | No-path and zero-power behavior; NMSE undefined |
| S1 | `S[0]=0.5` | Gain, polarity, baseline transport delay |
| S2 | `S[7]=0.5` | Delay and sample-history alignment |
| S3 | `S[3]=0.5, S[11]=-0.25, S[29]=0.125` | Signed sparse echoes and tap order |
| S4 | decaying sinusoid starting at tap 8, e.g. `exp(-m/40)*sin(2*pi*600*m/Fs)` for `m>=0` | Distributed acoustic-like path |
| S5 | tap near the largest representable effective delay | Circular-buffer/tail coverage |
| S6 | change S3 to another bounded signed FIR at a recorded frame | Re-identification and failure detection |

Normalize distributed responses to `sum(abs(S)) <= 0.75`, then quantize.
Check the bound again after quantization. This bounds output for bounded
input and keeps nominal tests away from clipping. Record P separately with
similar headroom. These discrete synthetic taps already define their gain;
do not apply the v2 generator's `8000/Fs` scaling a second time.

For an intentionally cancellable baseline choose
`P(z) = z^-D * S_eff(z) * C(z)`, where C is a short, bounded, causal
controller and D provides reference lead. Verify that the required
controller fits CTRL_LEN and the primary response fits the model history.
Use separate non-cancellable/insufficient-reference-lead cases as negative
tests. An arbitrary P/S pair need not permit good causal ANC.

## 5. Define sample time, sign, and the identification target

Use the DAC frame counter as the emitted-sample timebase. Decode `v[n]`,
the sample actually transmitted after gain, limiter, mute, and buffering.
The external plant computes `z[n] = FIR_Q23(S_ext, v)[n]`. Schedule an ADC
frame only from DAC samples already available when that frame begins;
never construct a microphone sample using a future DUT output.

A one-shot low-level impulse determines the complete command-to-microphone
latency, including TX frame selection, ADC frame assembly, CDC, and model
pipeline delay. Record the launch frame, all decoded DAC samples, and the
ADC frame carrying the first response. Repeat over reset/clock phases.
Do not remove an unexplained offset by correlation after every run.

Define `S_eff` from the **controller/probe command sample** to the
microphone sample used for adaptation. It includes fixed output gain,
transport delay, and external S. Require its support to fit PATH_LEN; at
24 kHz, 750 taps cover 31.25 ms. Compare ID coefficients to S_eff, not bare
S_ext. An external tail plus transport delay outside that window is an
expected model-length failure.

For the initial subtractive convention use `e = sat24(d - z)` and identify
positive `z` with the primary disturbance disabled. The core's positive
coefficient update is then evaluated against that convention. Also test
an additive physical-path convention (`e = d + z`): explicitly invert the
output or otherwise establish the corresponding effective sign. Do not
claim live stability based only on an arbitrarily favorable plant sign.

During ANC the same ADC frame supplies x and e, while its newly computed y
is transmitted later. The MATLAB model must reproduce this delayed loop
and the implementation's filtered-x history/update indexing. Existing
Phase 4 same-sample `e[n]=d[n]-S*y[n]` vectors are not a golden reference
for this schedule. A convergence failure after bit-exact agreement is an
algorithm/scheduling failure, not a reason to change the oracle's delay.

Use constant, settled gain and no limiting for linear ID/ANC acceptance.
The identification and ANC command-to-DAC routes must have the same delay
and gain, or the transition must compensate the difference explicitly.
A reference taken from post-gain DAC samples instead identifies a different
transfer function and must not be loaded blindly as command-domain shat.

## 6. Staged execution

### A. Existing-chain transport and regression

Run existing `cd sim; ./run_x` and Phase 3/4 integration regressions.
Add serial boundary/counter tests, CDC clock-phase sweeps, and output-stage
checks before adaptation. Measure every accepted frame, core completion,
and transmitted DAC frame; verify no duplication, reordering, torn stereo
pairs, or stale output after reset. Include startup FIFO fill explicitly.

Audit underflow semantics first: an idle empty poll is not a missed audio
sample; a required playback frame without its scheduled sample is. Verify
normal operation does not stay muted because the output FIFO is normally
empty between results. Check FIFO capacity/full behavior and pending-read
transactions when samples arrive close together.

### B. Known-path ANC through serial pins

Load known S_eff through the existing coefficient window. Inject generated
x and close P/S around decoded DAC output. Compare every accepted input,
raw y, post-stage v, residual e, and final controller coefficient to the
independent delayed fixed-point model. This validates existing live routing
without pretending that path identification is already connected.

### C. Identification core, then complete live identification

First verify the core directly, paced by `idle`, with generated probe and
microphone vectors. Compare zhat, ID error, power, divider gain, coefficient
updates, and final shat. Resolve the historical MATLAB mismatch at its
first differing operation, including truncation and integer widths.

Then extend the live control path with explicit ID start/stop, probe
routing, atomic probe/mic capture, accepted/completed counts, completion
status, and stopped-state coefficient readback. Define `id_sample_done`
separately from “N identification samples completed.” Ensure mode commands
are accepted while idle, before the first sample tick.

**Resolve the ID throughput gate before continuous 24 kHz ID.** Measure the
actual cycle count; the present architecture is too slow at 80 MHz with
750 taps. Preferred target is continuous full-rate ID after either datapath
optimization or a timing-closed higher PL clock (100 MHz is a candidate,
not a proven fix). A lower audio rate is a separate configuration and must
be identified again before ANC at another rate. Merely dropping every other
24 kHz ID sample changes the regression/history model and is not acceptable.
Offline capture-and-replay ID is a useful interim test, labeled offline;
it does not satisfy real-time ID acceptance.

Keep P disabled, start shat at zero, run broadband probe, stop at a completed
sample, freeze adaptation, and read coefficients. Validate on a held-out
probe sequence. Suggested initial duration is 48,000 samples at 24 kHz;
allow a declared longer case if the independent model needs it, with a
bounded timeout. Do not extend failed RTL runs indefinitely.

### D. Learned-path ANC, without replacing shat

Stop the probe and drain its response tail; preserve learned shat while
clearing controller/reference/filtered-x histories and establishing the
ANC frame epoch. This transition needs explicit support if the current
reset clears shat too. A full reset followed by software reloading the
RTL-readback coefficients is an additional persistence test, not the sole
proof of an in-core ID-to-ANC transition.

Run the same x/P scenario for output-muted baseline, known-path ANC, and
RTL-learned-path ANC. Use identical initial conditions and seeds. Compare
reduction and coefficient trajectories; retain the learned shat throughout
this ANC run. Include a controlled path change, detect loss of model
quality, and rerun ID before requiring restored reduction.

### E. Faults and recording

Inject DMA stalls, clock unlock, absent ADC frames, sustained core overload,
FIFO overflow, reset during activity, and mode switches. Check that capture
never stalls audio, and assert AXI-stream data/keep/last stability while
valid and not ready. A compliant drop policy preserves the pending beat
and counts later dropped frames (or uses a FIFO). Define capture packet
length/TLAST and test short final transfers and repeated S2MM arming.

Test mute at the serial pins: a word already latched by TX may finish;
require zero by a specified bounded subsequent frame, rather than assuming
an internal combinational mute instantly changes an in-flight word. With
stopped audio clocks verify static pin behavior and zeroed restart separately.
Audit hardware watchdog/deadline enforcement: software polling alone does
not establish the documented automatic mute guarantee. Add missing support
before marking those fault tests passed.

For the mode-3 live loopback service, exercise both `LOOPBACK_CTRL` channel
selections. Confirm that the selected RX reference or error sample is
duplicated identically on left and right TX slots, that MM2S playback is not
consumed while loopback is enabled, and that disabling loopback returns the
TX path to its muted idle state.

## 7. Oracles and acceptance gates

Implement Q1.23 multiply/shift/saturation at the exact operation boundaries
used by each datapath. In particular, use arithmetic truncation, wide ID
gain intermediates, saturating subtraction, and the output stage's previous
applied-gain value on each update. Do not substitute floating-point FIRs or
one final saturation for all intermediate quantization.

| Gate | Proposed acceptance |
|---|---|
| Serial and transport correctness | Zero bit/sample mismatches, unknown values, duplication, reordering, or nominal frame losses |
| Deterministic arithmetic | Zero integer mismatches against the reconciled model; any approved exception is operation-specific and reported separately |
| ID quality, nonzero nominal paths | `10*log10(sum((shat-S_eff).^2)/sum(S_eff.^2)) <= -30 dB`; delay correct; no nominal clipping |
| Held-out ID prediction | Prediction-error power at least 25 dB below microphone signal power in noiseless nominal cases |
| ANC performance | At least 10 dB reduction for the constructed cancellable cases and within 1 dB of the delayed fixed-point model |
| Timing | Full-rate worst-case acceptance-to-idle below the shortest actual frame interval; no accumulating FIFO backlog |
| Capture | Correct frame layout, packet termination and counts; audio remains identical with recording stalled |
| Recovery | Bounded documented mute response, sticky fault evidence, clean restart with no stale frames |
| Endurance | 30 minutes at 24 kHz on hardware, no unexplained audio loss or fault; capture drops only in intentional stall cases |

Quality thresholds are proposed targets to qualify in MATLAB before RTL
acceptance, not measured results. Fix durations and analysis windows in the
case manifest before comparing RTL. Use the last 0.5 seconds initially for
steady-state power, and report the full convergence curve. Compute ANC
reduction as `10*log10(sum(d_baseline.^2)/sum(e_active.^2))` over matching
windows. Report clipping, peaks, coefficient error, and worst-case cycles
alongside reduction. For zero paths/silent signals use absolute error bounds
instead of undefined logarithmic metrics. Noisy and non-cancellable cases
have separately declared expectations and must not inherit nominal targets.

## 8. Deliverables and hardware progression

Proposed new artifacts:

- `matlab/gen_phase5_synthetic_vectors.m` and a delayed live-loop reference model.
- `tb/phase5/` independent serial models, integer plant, scoreboards, and fault cases.
- `sim/run_phase5_synthetic.sh` using Xcelium/xrun, with fast transport tests,
  full-length convergence cases, and a nonzero exit for mismatches/timeouts.
- Per-case manifest, integer streams, final shat/w, frame/cycle log, comparison
  CSV, convergence plots, and machine-readable PASS/FAIL/SKIP summary.
- Follow-up RTL/software changes for probe routing, ID throughput/control,
  readback, history transition, diagnostics, and any failures exposed above.

Run a short transport suite first, then direct-core ID, serial known-path
ANC, serial ID-to-ANC, and top-level register/DMA tests. Small filters may
accelerate smoke tests but cannot replace the 750/1050-tap configuration.
Record source revision and dirty diff, tool versions, and clock settings;
the current workspace contains unrelated FPGA/MMCM edits that this plan
does not modify or validate.

For FPGA verification, use a second FPGA or external digital I2S emulator
clocked from DUT BCLK/LRCK. It receives the DUT DAC stream, applies the
known synthetic P/S paths and generated x, and returns the stereo ADC
stream. Account for its fixed frame latency in S_eff. Disconnect the Pmod
ADC data driver before another device drives that input. An internal
pin-level loopback fixture is an interim option, but does not exercise all
external electrical connections.

Finally connect the Pmod codec and perform line-level loopback and then the
controlled acoustic test following the existing connection plan. Analog
codec/room responses cannot be made equal to a chosen digital FIR: identify
and compare their measured response statistically. Synthetic serial tests
establish deterministic Phase 5 digital correctness; measured codec clocks,
electrical operation, and the live ANC demonstration remain the platform's
separate Phase 5 hardware exit criteria.
