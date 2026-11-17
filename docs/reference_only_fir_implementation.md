# Reference-only fixed-FIR model and RTL

This implements the [fixed-FIR proposal](reference_only_fixed_fir_anc_proposal.md)
as an offline measured-data model, coefficient exporter, standalone synthesizable
core, and sample-domain wrapper. The model was built and evaluated before RTL
implementation. The existing FxLMS/Aurras/engine board modes are unchanged.

The new core has no error-microphone input. Its wrapper copies error samples to
an analysis output only. There is no adaptive update, error-derived gain change,
filter selection or error-derived mute in this controller.

## Model and coefficient selection

Run from MATLAB:

```matlab
addpath('/data/fxlms/matlab');
design_reference_only_fir;
```

`matlab/design_reference_only_fir.m` fits controllers using the moved-reference
recordings in `lab/results/2026-11-12_moved_reference_noise/`. The first 18 seconds
of the training segment fit a stationary regularized Toeplitz model. The remaining
training segment selects among 128/256/512/750/1050 taps, four output-effort
penalties and two coefficient penalties. The objective combines full-band
residual power with four times the 180–1000 Hz residual power.

Training peak output and calibrated feedback-loop constraints are enforced by
radially scaling each candidate. This is a feasible conservative construction,
not an exact solution of a constrained least-squares problem. Select the shortest
eligible filter within 0.15 dB of the best training holdout band score. Operating
gain and sign are incorporated into the exported coefficients.

The first prototype ignored feedback when selecting coefficients. Its 1050-tap
candidate improved no-feedback simulation but tripped the guard with the supplied
reference-feedback FIR. That rejected prototype is preserved in
`initial_feedback_rejected/`. The corrected selection constrains the nominal
and repeat feedback models before evaluating candidates. The validation seed was
reused after this correction and is not an untouched final acoustic acceptance
set. No validation attenuation score is used to rank the corrected candidates.

For an FIR loop response h, the code bounds its continuous-frequency magnitude by
the largest of 16384 FFT-bin magnitudes plus `pi/16384 * sum(k*abs(h[k]))`.
This follows from a derivative bound and the distance to the nearest FFT bin.
Both measured feedback models are limited to a bound of 0.35, leaving modeled
small-gain margin for a factor-two feedback increase. The reference-feedback
identification is weak; this bound applies to the supplied FIRs, not to every
possible physical path. Quantized coefficients are checked against the same bound.

The selected design is:

| Item | Value |
|---|---|
| Sample rate | 24 kHz |
| FIR length | 256 taps |
| Reference input | Signed 24-bit Q1.23, raw ADC units |
| Coefficients | Signed 24-bit integers with 29 fractional bits |
| Operating gain/polarity | Folded into coefficients, no extra inversion |
| Startup ramp | Q0.16, step 64; reaches unity after 1024 accepted samples |
| Symmetric output limiter | 65536 Q23 counts |
| Pre-limiter guard | 58982 Q23 counts; threshold equality trips |
| Design peak allowance | 0.0035 FS |
| Additional command schedule | One audio frame in the acoustic model |

The coefficient format is `integer / 2^29`, not Q1.23. Its maximum representable
positive coefficient is approximately 0.015625. Coefficients are checked for
signed-24-bit range before export, not silently clipped. These files are not
compatible with the existing Aurras or FxLMS loader formats.

The MATLAB script compiles `reference_only_fir_mex.c`, an integer oracle and
closed-loop plant simulator. It checks half-LSB ties of both signs, a native
MATLAB int64 replay prefix, zero-plant identity, external one-frame scheduling,
and exact replay of the reference input produced by the modeled feedback loop.
The error signal only enters the acoustic metric calculation, never controller
arithmetic or faults. Reference ADC quantization is modeled; predicted error ADC
clipping is reported without feeding it back into control.

## RTL interface and arithmetic

The files are:

- `kr260_dma/fpga/rtl/reference_only_fir_core.sv`: configurable fixed FIR,
  coefficient loading, startup ramp, limiter and latched faults.
- `kr260_dma/fpga/rtl/reference_only_anc_stream.sv`: sample-domain wrapper with
  independent reference/error analysis outputs.

`TAPS` supports 1 through 1050. A reference-history ring buffer avoids shifting
the entire delay line. A valid-history count masks uninitialized or stale RAM
entries; reset and reload do not require clearing the RAM contents. History is
coded for block RAM; coefficient storage is selected by synthesis.

Each tap takes two clocks: registered memory read and multiply/accumulate. The
24-by-24 product is signed 48-bit; all products accumulate without truncation in
a signed 64-bit register. The worst-case sum is bounded by `1050 * 2^46`, which
fits comfortably in signed 64 bits. The Q0.16 ramp multiplies the complete sum
using 17 shift/add cycles in an 82-bit datapath. This avoids a separate large
combinational ramp multiplier.

One final round-to-nearest, ties-to-even shift by `coefficient_fraction + 16`
produces the DAC-domain integer. Rounding is registered before guard/limiter
comparisons. The pre-limiter magnitude is compared against the guard before
clamping to the symmetric limiter. A large value cannot wrap into an apparently
safe 24-bit output because the comparisons precede narrowing.

Normal command latency is `2*TAPS + 20` clocks after input acceptance:
532 clocks for the selected filter, 2120 clocks at 1050 taps. At 100 MHz these
are 5.32 and 21.20 microseconds, below the 41.67-microsecond 24 kHz period.
The error-analysis outputs appear immediately after input acceptance; their
valid pulse is independent of the later command-valid pulse.

The accepted command must be scheduled by a board wrapper at the modeled next
audio-frame boundary. The computation time is already inside that frame; do not
add it again as a second modeled audio delay. An integration with a different
command boundary requires revalidating the physical model and exported manifest.

### Loading and streaming contract

1. Assert synchronous active-low `rst_n` for at least one rising clock edge.
   Reset clears loaded/fault state, output and history validity.
2. While idle, pulse `load_begin` with fraction 0–30, ramp step 1–65536, and
   positive limiter/guard thresholds no greater than 8388607. These values latch
   for the entire run. Configuration pins changing afterward have no effect.
3. Write every coefficient exactly once in ascending address order, starting at
   zero, with `coef_we`. The core remains unavailable until the last write.
   `load_begin` and `coef_we` must not occur together.
4. Present `reference_in` with `sample_valid`. A sample is accepted only when
   `sample_ready` is high. Standard valid/ready holding is allowed while busy;
   a source that cannot hold samples must signal losses through `transport_fault`.
   This fault input describes reference/controller/DAC transport, not an
   independent error-analysis recording overflow.
5. Consume the one-clock `command_valid` pulse. There is no output backpressure;
   the board integration must supply storage/scheduling and transport monitoring.
6. Reload only while idle. A new load clears history validity and restarts the
   ramp. Loading during computation, out-of-order writes, or writes without a
   load transaction latch a configuration fault. Fault recovery requires reset
   and a complete reload.

### Faults

| Bit | Cause |
|---|---|
| 0 | Accepted raw reference equals either signed 24-bit rail |
| 1 | Rounded command magnitude reaches or exceeds the configured DAC guard |
| 2 | External transport fault |
| 3 | Invalid configuration or coefficient-loading protocol |
| 4 | Explicit operator stop |

Faults latch and force `command_out` to zero. Reference-rail and DAC-guard failures
complete the triggering transaction with a zero command. External stop/transport
faults abort an in-flight transaction and suppress its completion. External fault
bits are ORed into the latch, so simultaneous stop and transport faults remain
visible. Faults arriving after a prior fault are also retained.

The eventual DAC integration must treat `faults != 0` as a force-mute signal;
it must not wait for a command-valid pulse after an aborted transaction. No error
microphone signal participates in these protections. Existing deployed raw-error
guards are not modified or bypassed by this implementation.
Reset and `loaded == 0` must also mute and clear the held DAC command, so a
coefficient reload cannot expose a command left over from a previous run.

## Verification and synthesis

Run the dedicated regression after generating the MATLAB evidence:

```bash
kr260_dma/fpga/sim/run_reference_only.sh
```

It uses Xcelium and the repository's Cadence environment. `REPLAY_SAMPLES=4096`
requests a shorter main replay; default is all 576000 recorded samples. The
script also tests the one-tap and 1050-tap parameter boundaries. The independent
Python oracle exercises signed rounding, ramping, limiter and guard boundaries,
raw-reference rails, history wrapping and randomized coefficient configurations.
The core testbench adds configuration errors, reload, reset during computation,
and simultaneous stop/transport abort checks. The unit test is also registered in
the existing `kr260_dma/fpga/sim/run_units.sh` suite.

Recorded replay instantiates three complete wrappers with identical reference
samples and zero, recorded, and pseudorandom/error-rail analysis samples. Every
command must match the MATLAB oracle; all command, ready, fault, limiter and
analysis-capture checks must pass. Changing error data cannot affect control.

The isolated Vivado check is:

```bash
/data/tools/Xilinx/Vivado/2024.2/bin/vivado -mode batch \
  -source kr260_dma/fpga/sim/synth_reference_only.tcl
```

It synthesizes and places/routes the 256-tap wrapper for `xck26-sfvc784-2LV-c`
with a 100 MHz clock, an explicit OOC clock source and 2 ns input/output delays.
It does not open or modify the production project. Routed timing and utilization
are recorded in the [implementation evidence](../lab/results/2026-11-12_reference_only_fir/README.md).
Out-of-context timing is not full-board timing closure; I/O/clock integration and
actual DAC command alignment still require verification in the board design.

For a same-data/same-window simulation comparison with the existing Q23 FxLMS,
run `compare_reference_only_baseline` in MATLAB after the fitter. The fixed FIR
is pretrained offline; the adaptive baseline starts with zero weights, so the
result includes that startup difference. Neither row is a new FPGA measurement.

## Scope and deployment boundary

This implementation delivers the simulation model, frozen coefficient artifact,
reference-only RTL core/wrapper, deterministic tests and isolated implementation
check. It does not allocate a new `CW_MODE`, change the AXI register ABI, create
a replacement board bitstream or claim acoustic acceptance. Board integration
needs an explicit coefficient/configuration loading interface, manifest/hash
validation, command scheduling, force-mute wiring and synchronized capture before
a bounded physical trial. The selected manifest deliberately states
`hardware_acoustically_accepted=false`.

## Separate REF1 board experiment (2026-11-13)

The real-noise experiment adds an isolated board image and tool under
`lab/results/2026-11-12_reference_only_real_noise/`; the production top and tool
remain unchanged. REF1 identifies as `0x52454631`, app
`kr260_axil_dma_reference`, and adds mode 7 with the 256-tap controller.
The actual coefficient RAM now has synchronous idle readback. The board adapter
is `kr260_dma/fpga/rtl/reference_only_board_core.sv`.

Upload address 1003 starts a load session with `{0, ramp[16:0], fraction[5:0]}`;
addresses 0–255 then load sequential coefficients. Readback bank 3 selects the
actual coefficient RAM. Addresses 840–843 report faults, load/ready/busy state,
fraction and ramp. Loading requires idle mode and disabled audio. Existing
SHAT writes outside a reference load session do not configure this controller.

`reference-record` validates a typed manifest, resets and loads the core, checks
all 256 readback words and configuration, then captures raw microphones, actual
DAC and exact core transactions using the existing 32-byte diagnostic frame ABI.
Its manifest binds the coefficient FNV-1a hash, 24 kHz rate, 256 taps, coefficient
fraction, ramp, unity reference input, output enable, limiter and guard.

The output gain register is an enable for REF1: zero is silent, 8388607 enables
the already-scaled DAC-domain command. Other values mute. There is no second Q23
multiplication or extra polarity change. Unloaded state, core/transport faults,
manual mute and mode exit clear or mute the held output. Error ADC samples enter
capture only; they do not enter this core or its runtime guards. The external
wrapper monitors DAC peaks and timeout; error levels are analyzed after captures.

Full board timing passes (setup 0.894 ns, hold 0.010 ns). RTL board tests verify
coefficient readback, exact DAC mapping, muting and error-input independence.
The on-board 48,000-sample Phase4 regression remains bit-exact. Acoustic results,
limits and restoration status are recorded in the experiment README.

The [improvement plan](reference_only_fir_improvement_plan.md) reviews these
results, rejects a simple post-fit DC-removal shortcut, and proposes fitting
across multiple recordings with explicit frequency and feedback constraints.
