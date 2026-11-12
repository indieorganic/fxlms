# Reference-only FIR: measured-data model and RTL implementation

Implemented on 2026-11-12 from the committed
[proposal](../../../docs/reference_only_fixed_fir_anc_proposal.md).
The [implementation document](../../../docs/reference_only_fir_implementation.md)
defines the arithmetic, loading, fault and board-integration contracts.

The delivered controller is a fixed, causal **256-tap FIR at 24 kHz**. Error-mic
samples go only to an analysis stream. The offline model uses existing error
recordings to design and evaluate the filter; no runtime control or guard depends
on the error microphone. No board application, production bitstream or existing
raw-error guard was changed. There was no new physical ANC trial in this task.

## Model result

The fitter uses the latest moved-reference training recording and freshly
measured physical paths. It compares five tap lengths and eight regularization
settings per length, with separate fit and holdout portions inside the training
recording. Selection favors the shortest filter within 0.15 dB of the best
eligible training holdout score, subject to output and modeled feedback margins.
The validation recording does not determine candidate ranking.

The original no-feedback selection failed the modeled DAC guard when reference
feedback was included. That result is retained in `initial_feedback_rejected/`.
The fitter was corrected to constrain the feedback models before selection, then
rerun using training scores. Validation was reused after this correction; a new
untouched dataset is still required for final acceptance. The weak feedback-path
identification also limits confidence outside the supplied plant models.

| Quantized model, validation seconds 2–24 | Overall | 180–1000 Hz |
|---|---:|---:|
| Selected fixed FIR, nominal measured feedback | +1.072 dB | +1.389 dB |
| Selected fixed FIR, no reference feedback | +1.069 dB | +1.383 dB |
| Existing Q23 FxLMS, matched inputs/window | −0.017 dB | −0.077 dB |

The FIR is pretrained; the adaptive baseline begins with zero weights. On the
matched final-six-second window the fixed FIR gives +1.206/+1.460 dB overall/band,
versus −0.027/−0.125 dB for FxLMS. See `matched_baseline.json`; these are all
simulations, not hardware attenuation measurements.

Nominal peak DAC is **0.00089574 FS** (7514 Q23 counts), below the 0.0035 FS
design allowance and 58982-count guard. There is no modeled limiting, reference
clipping, error clipping or guard trip. The selected training holdout gives
1.551 dB band reduction with the feedback model included. Calibration-repeat,
half-probe, ±10% secondary gain, ±1-sample secondary delay, and doubled-feedback
sensitivity cases all remain guard-free. Band reduction ranges from 1.316 to
1.443 dB; overall reduction ranges from 0.478 to 1.099 dB. Sensitivity tests are
not a universal stability or acoustic-performance guarantee.

The exported coefficients are signed 24-bit integers with **29 fractional
bits**, not Q1.23. The manifest records raw-reference input scaling, embedded
gain/polarity, rounding, one-frame external command schedule, ramp and limits.
Coefficient SHA-256:
`7cf1717859503cf1ee8cbbcdc75c829fff0ff9ed6347d9d9ac98b865ce5f6b46`.
The manifest is a new `REFERENCE_ONLY_FIR_V1` format, not an Aurras loader file.

## Digital verification

- Independent Python integer oracle: **102 cases / 6489 samples**, covering
  signed half-LSB rounding, ramping, limiter/guard thresholds, rail faults,
  random coefficients, history wrap and large products. Additional SV tests
  check reset/reload, partial/out-of-order loading, invalid configuration,
  coefficient edits while busy and simultaneous transport/stop aborts.
- Full recorded MATLAB-to-RTL replay: **576000 samples**, zero mismatches.
  Three wrappers run simultaneously with zero, recorded and pseudorandom/rail
  error-analysis streams. All produce identical commands and status, while their
  analysis outputs preserve their respective error samples.
- Parameter boundaries: **4096 samples each** at 1 tap and 1050 taps, also with
  three independent error-analysis streams, zero mismatches.
- MATLAB checks: signed ties-to-even, native int64 4096-sample oracle, zero-plant
  identity, one-frame command scheduling and exact replay of the reference
  signal produced inside the modeled feedback loop.
- Verilator `--lint-only -Wall` passes without warnings.

Normal command latency is **532 clocks** at 256 taps and **2120 clocks** at
1050 taps. Both meet the 24 kHz sample deadline at 100 MHz. The core's output is
not itself an I2S frame scheduler; integration must preserve the modeled command
boundary and connect loaded/fault state to the physical DAC mute.

The initial testbench had a ready-signal delta-cycle sampling issue and a
32-bit timeout-literal overflow; both were corrected. Final logs, rather than
those failed testbench runs, establish the replay pass.

## Isolated FPGA implementation check

Vivado 2024.2 synthesized and placed/routed the sample-domain wrapper for
`xck26-sfvc784-2LV-c` at **100 MHz**, with an explicit OOC clock-source site and
2 ns input/output-delay assumptions. Final results:

| Item | Result |
|---|---:|
| Setup slack | +2.902 ns |
| Hold slack | +0.014 ns |
| LUTs | 1555 |
| Registers | 534 |
| DSP48 blocks | 2 |
| RAMB18 blocks | 1 |

History uses block RAM; coefficients use distributed RAM in this implementation.
Full-product arithmetic uses one logical 24-by-24 multiply, mapped to two DSPs.
The startup-ramp scale uses a sequential shift/add datapath.

A combined rounding/guard/limiter stage initially missed setup by 0.184 ns; its
report is retained in `synthesis/pre_pipeline/`. Pipelining rounding separately
from output protection fixed setup. Post-route hold optimization resolved a
small input-boundary hold violation. The final report is
`synthesis/timing.rpt`, with machine-readable result in `synthesis/result.json`.

This is out-of-context implementation, not board timing closure. OOC boundary
routing warnings and DSP-pipelining advisory warnings remain in the tool reports;
there is no full-board I/O placement, I2S integration or acoustic acceptance.

## Reproduction

From MATLAB, with `/data/fxlms/matlab` on the path:

```matlab
design_reference_only_fir;
compare_reference_only_baseline;
```

From the repository root:

```bash
kr260_dma/fpga/sim/run_reference_only.sh
/data/tools/Xilinx/Vivado/2024.2/bin/vivado -mode batch \
  -source kr260_dma/fpga/sim/synth_reference_only.tcl
MPLCONFIGDIR=/tmp/anc-mpl /usr/bin/python3 \
  lab/results/2026-11-12_reference_only_fir/plot_model.py
```

`model_report.json` contains all candidates, selection, validation and sensitivity
results. `design.mat`, `coefficients.hex`, `manifest.json` and `replay.txt` are
the selected design and deterministic replay artifacts. `rtl/` contains the
final simulator logs; simulator databases and native MEX binaries are disposable
generated artifacts. The new unit is registered in the board-port unit suite;
the entire legacy suite was not rerun because no shared datapath or arbiter RTL
was changed.

Board deployment still requires mode/register integration, typed manifest
validation, coefficient loading/readback, force-mute wiring, synchronized capture
and a bounded acoustic test. The exported manifest explicitly leaves hardware
acoustic acceptance false.
