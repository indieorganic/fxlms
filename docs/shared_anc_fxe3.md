# FXE3: calibrated Aurras, shared protection, and engine experiments

Implementation of `aurras_anc_engine_design_review.md`, including the follow-up
review. FXE3 (`0x46584533`) retains FxLMS mode 2, Aurras mode 5, engine mode 6,
and REC2's original raw stereo packet format. The existing FXE2 bundle is retained.

## Changes and boundaries

- Aurras and engine default to zero output gain. Other output commands now use
  `8388607` for their positive-unity default; `8388608` is rejected, not wrapped
  to negative unity. Explicit `-g` must be an integer in −8388608..8388607.
- Aurras requires FXE3 and a typed coefficient manifest. The tool checks FIR hash,
  signed output gain, mic gains, limiter, and ramp against that manifest. Engine
  commands retain the FXE2 calibration flags and effective-SHAT provenance.
- Reserved coefficient write address 1001 selects actual coefficient-bank
  readback: 0 legacy SHAT, 1 Aurras FIR, 2 engine Q15 SHAT expanded to Q23.
  Read addresses 0..749 then access the selected bank. The tool restores bank 0
  after verification. Address 1000 retains runtime engine mu.
- Aurras and engine share the raw-error protection monitor and physical DAC mute.
  A session starts at DMA reset. Muted idle ADC frames collect baseline; first
  entry to mode 5/6 freezes it. Trips persist across mode switches, shutdown and
  restart until DMA reset. A new tool command resets, reloads coefficients and
  collects a new baseline. At least one second of baseline is required. FxLMS
  protection is unchanged; it still needs the external DAC guard for lab tests.
- Simultaneous guard reasons are ORed together. Existing addresses 800..815 and
  `engine_guard_*` field names are retained for compatibility. New addresses
  816/817 report the zero-based active trip frame; 818/819 report limiter events.
  The trip-frame value is meaningful only when trip bits are nonzero. Read split
  telemetry after stopping; live multiword values are not atomic snapshots.
- The top-level response mux prioritizes an in-flight core over a newly selected
  idle core. Changing mode cannot discard the draining core's response. Operators
  should still stop and start sessions through the tool, which clears histories.
- Invalid captures save all completed DMA packets plus a one-byte-per-frame
  `_markers.bin`. Metadata declares transport/marker/capture validity and actual
  versus requested lengths. Exit 3 denotes a guard trip; 4 denotes failed
  transport or marker validation. A failed record is diagnostic evidence, never
  a valid full-interval attenuation result. No completed packet means no WAV.

## Output snapshot capture

Append `--trace-output` to `live-record`, `aurras-record`, or `engine-record`.
FXE3 is required. The same 64-bit REC2 frames contain held pre-output-stage `y`
on the left and physical post-gain/limiter/mute DAC on the right. Both are sampled
at the ADC frame edge, with metadata `capture_layout=FXE3_OUTPUT_SNAPSHOT_V1`.
They **replace** the microphone channels. This is a separate bounded debug mode,
not four-channel simultaneous recording or an exact trace of every PL completion.
The held command and DAC may correspond to different pipeline instants; preserve
that boundary when modeling latency. Raw captures remain `REC2_RAW_STEREO`.
A future simultaneous four-channel layout still requires a new transport ABI.

## Causal Aurras fitting

`lab/scripts/host_scripts/anc_calibration.py` replaces uncalibrated P/S truncation.
It estimates the primary transfer/coherence from synchronized ANC-off recordings,
fits a causal FIR of up to 750 taps, and uses separate held-out recordings to
select regularization. It uses an ADMM solver with separate coefficient/L1 and out-of-band magnitude
projections, then scales conservatively to verify the quantized bounds. It reports
iteration count and primal/dual residuals; finite iteration results are feasible
conservative candidates, not a claim of global constrained optimality.

The shared gain convention is:

```text
S_id = g_id * g_error_id * S_physical
S_engine = S_id * (g_output/g_id) * (g_error/g_error_id)
H_Aurras = (g_id*g_error_id/(g_reference*g_output)) * P_raw/S_id
```

`S_physical` includes the delay from the declared controller-output boundary to
the raw error input. Feedback FIR `F` uses the same output boundary to the raw
reference input, at unit DAC gain. The fitter checks the sufficient small-gain
bound `uncertainty * |g_reference*g_output| * ||F||1 * ||H||1 < limit < 1`.
This is conditional on the measured linear FIR and uncertainty allowance; it
cannot certify an unmeasured, moving or nonlinear acoustic arrangement.

Copy `aurras_calibration.example.json` and fill in real paths and measured feedback
provenance. Its blank feedback fields deliberately cannot produce a live filter.
`identify-record --id-reference` identifies the DAC-to-reference path by swapping
core input roles; raw left/right WAV ordering stays unchanged. Divide its SHAT by
its identification DAC/error gains to obtain the unit-gain feedback estimate.
Record `identified_path=reference` alongside this estimate. Normal identification
records `identified_path=error`. Validate identified paths against a separate
probe before making strong acoustic claims; delay/gain errors remain possible.

```bash
OPENBLAS_NUM_THREADS=1 /usr/bin/python3 lab/scripts/host_scripts/anc_calibration.py \
  calibration.json aurras.hex --taps 128
```

Outputs are `aurras.hex`, `aurras.manifest` (strict runtime contract) and
`aurras.json` (calibration, source SHA-256 values, fit and prediction results).
FNV-1a in the runtime manifest detects accidental wrong files; it is not an
authentication mechanism. Rounding is checked before writing hexadecimal taps;
positive near-unity values cannot wrap into negative Q1.23. The prediction uses
integer FIR inversion, clipping, signed gain, gain ramp and limiter arithmetic,
then a floating linear plant. Bounds apply to the declared input envelope;
out-of-band checks use an 8192-point frequency grid.

MATLAB wrappers now require the calibration contract:

```matlab
make_aurras_ir('calibration.json','aurras.hex',128)
predict_aurras_ir('off_left.wav','off_right.wav','shat.hex', ...
                 'aurras.hex','calibration.json')
```

They invoke system Python with NumPy/SciPy. The old five-argument fitter signature
is retired. `make_aurras_delay_ir` remains a diagnostic coefficient generator;
its output still needs a runtime manifest and is not a calibrated cancellation
filter.

Example board commands, after discovering UIO nodes:

```bash
# Values must exactly match the generated manifest.
./kr260_anc_tool aurras-record -s aurras.hex --coef-manifest aurras.manifest \
  -g 131072 -l 65536 --ref-gain 0.5 --err-gain 0.5 -t 24 -o aurras_trial \
  -r /dev/uio5 -u /dev/uio4

./kr260_anc_tool engine-record -s error_shat.hex \
  --engine-id-gain 0.03125 --engine-id-err-gain 0.5 --engine-mu 24576 \
  -g 131072 -l 65536 --ref-gain 0.5 --err-gain 0.5 -t 24 -o engine_trial \
  -r /dev/uio5 -u /dev/uio4

./kr260_anc_tool identify-record --id-reference -g 262144 \
  --ref-gain 0.5 --err-gain 0.5 -t 20 -o feedback_id -r /dev/uio5 -u /dev/uio4
```

The identity probe is audible. Keep host noise off during identification and
verify raw clipping. Recalibrate after changing microphones, speaker positions,
physical gains or transport delay.

## Engine objective experiments

`UPDATE_OBJECTIVE` is a synthesis/testbench parameter, not a runtime switch:

- 0: unchanged FXE2 first difference (the deployed default).
- 1: matched DC rejection followed by a first-order low-pass at both update inputs.
- 2: matched DC rejection without that low-pass.

The DC estimator uses shift 8; low-pass uses shift 2. Filters run on error and
filtered reference only; physical output and guard remain unfiltered. Filter state
resets with session history, while SHAT and mu retain their existing contracts.
Normalization uses the actual filtered-reference power. Neither alternative is
promoted to the default: the recorded-path synthetic matrix shows sensitivity
to mu and path/feedback errors.

`sim/anc_engine/run_reference.py --q24 --objective 1` (or 2) generates independently
configured C vectors and runs bit-exact RTL comparison. `robustness.py` evaluates
3 objectives × 3 mu values × 12 scenarios, 4 seconds each. It includes path gain
and polarity, integer/fractional delay, an echo, feedback, bursts, weak reference,
and limiting. It is a model using measured SHAT as nominal truth, not independent
physical validation. Leakage, limiter-driven adaptation freeze and automatic mu
scheduling are not enabled by these experiments.

## Build and validation

Build with `kr260_dma/fpga/build_axil_dma_record.tcl`, which emits
`kr260_axil_dma_engine3_top.xsa`. Bundle separately under `app_axil_dma_engine3`;
its `manifest.json` records image, tool/RTL hashes and matching binary/XSA hashes.
Compile the tool on the board, not by x86 cross-compilation. Keep older bundles.

Run `kr260_dma/fpga/sim/run_units.sh`, both C configuration tests, and
`lab/scripts/host_scripts/tests/test_anc_calibration.py`. The real-top test stubs
only the PS/DMA block design and clock wizard; it checks bank selection, guard
routing, in-flight mode ownership and trace layout. Separate packet/FIFO tests
retain DMA transport coverage. Board scripts and evidence are under
`lab/results/2026-10-14_shared_anc/`.

Acoustic gates remain separate: fresh calibration, verified excitation, no raw
clipping, no guard trips or transport faults, settled equal windows and off-level
recovery. Require at least three valid repetitions with varied controller order.
Report total error, individual tones, non-tone band and out-of-band effects with
median/spread. A failed fit or physical gate is a result to retain, not grounds
to increase gain or declare the plan acoustically accepted.
