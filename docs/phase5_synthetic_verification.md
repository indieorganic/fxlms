# Phase 5 synthetic verification implementation

This document describes the implemented simulation flow and the associated
RTL/software changes. The original
[verification plan](phase5_synthetic_verification_plan.md) remains the
requirements and review history. Simulation passes do not establish FPGA
static timing, MMCM accuracy, codec behavior, or acoustic performance.

## Run the tests

From the repository root:

```sh
./sim/run_phase5_synthetic.sh smoke
./sim/run_phase5_synthetic.sh full
```

Both commands use Cadence Xcelium/xrun, MATLAB, and Python with NumPy and
Matplotlib for PNG plots. The default Xcelium
setup is `$HOME/xc2403.env`; override it with `XCELIUM_ENV`. The smoke
suite uses 1,024 identification and ANC samples. The full suite uses
48,000 samples for each stage, with PATH_LEN=750, CTRL_LEN=1050, an 80 MHz
AXI/FxLMS clock, and the X6-derived audio model: approximately 24.57265 MHz
RX and 49.14530 MHz TX (exact 2:1).

The complete command runs:

1. Async FIFO capacity, wrap, overflow/underflow, limiter/mute, and fault tests.
2. AXI-Lite independent address/data timing and ID/readback register checks.
3. Production `fpga_top` with an AXI-Lite PS model and ideal Clocking Wizard
   replacement: serial loopback ID, readback, watchdog mute, and recovery.
4. Phase 3 and Phase 4 through the shared arbiter, compared against the
   existing MATLAB vectors, with stream stalls and packet boundaries.
5. Independent I2S boundary patterns, stereo atomicity, padding, and clock ratios.
6. MATLAB vector generation and direct-core ID against six synthetic plants.
7. Serial ID-to-ANC with white noise, tonal noise using learned coefficients,
   and tonal noise using a known path. The known-path run offsets audio-clock
   phase by 13 ns to exercise different CDC alignment.
8. In the tonal learned-path case, reverse secondary-path polarity, identify
   it again, and verify recovered ANC while the primary path stays unchanged.
9. Independent delayed MATLAB comparison, quality gates, and convergence plots.

For focused debugging, using vectors from a prior complete invocation:

```sh
./sim/run_phase5_units.sh
./sim/run_phase5_synthetic.sh full serial white
./sim/run_phase5_synthetic.sh full serial tone
./sim/run_phase5_synthetic.sh full serial known
```

`serial` runs only the named RTL case and labels its result `serial_only`;
it does not claim that the full suite or MATLAB analysis passed. Do not
run two instances of the same suite/scenario concurrently: they share an
output directory. The existing main regression is still:

```sh
cd sim
./run_x
```

## Generated inputs and arithmetic

`matlab/gen_phase5_synthetic_vectors.m` generates bounded white probe noise
(seed 7), white reference noise (seed 19), a 120/240 Hz multitone reference,
and a separate measurement-noise vector (seed 31). The latter is an exported
extension input; the current acceptance cases are noiseless plants.

The six direct-ID plants are zero, gain, delayed gain, signed sparse echoes,
a normalized decaying sinusoid, and a tap near the history-buffer tail.
Decimal and Q1.23 hex files, integer ID intermediates, final coefficients,
and a manifest are generated under the selected result directory. No
external WAV file or measured room response is required.

The serial plant is the sparse echo response at taps 3, 11, and 29 with
values 0.5, -0.25, and 0.125. Independent pin-level models transmit ADC
frames and decode DAC frames. The plant consumes the decoded, post-gain
DAC samples. The resulting command-to-microphone delay is **three frames**:
its effective taps are 6, 14, and 32. The primary path provides sufficient
reference lead for causal cancellation. No testbench force/load replaces
the learned path in the learned-path ANC case.

The live RTL probe uses xorshift32 (shifts 13, 17, 5), seed 7, with the
signed upper 24 bits shifted right by 3. It is reproducible independently
of MATLAB's PRNG. The serial scoreboards compute their oracle from the
accepted probe/microphone pair, and check every coefficient update.

Identification now calculates probe power on MAC1 concurrently with the
MAC0 path dot product. The measured direct-core latency is 3,070 clocks;
the serial transaction scoreboard measures 3,071 clocks. Both fit inside
the 3,333-clock minimum frame budget. This is simulation latency evidence,
not FPGA timing-closure evidence.

The ID oracle explicitly matches the RTL denominator floor of 1024 and
its wide Q23 normalized gain. The final ID coefficient increment now uses
round-to-nearest, ties toward positive infinity:

```text
eu = (eid * probe_history) >>> 23
increment = (wide_gain * eu + 4194304) >>> 23
shat = saturate24(shat + increment)
```

This is an intentional ID arithmetic change: the previous final arithmetic
shift accumulated a negative coefficient bias, preventing the distributed
synthetic path from reaching the proposed quality target. The new direct
ID tests compare every zhat, error, gain, and final coefficient exactly.
ANC arithmetic remains unchanged. The legacy v2 generator retains its
historical ID arithmetic; use the new generator for the new ID oracle.

## Production behavior changed

- `id_done` pulses for each completed ID sample; microphone input is latched
  at acceptance. Mode commands and sample ticks are separate transactions.
- Starting ID clears the probe history and shat. Starting ANC clears the
  controller/reference/filtered-x state while preserving shat.
- The shared arbiter carries live ID requests and stopped-state shat readback.
- Live ID sends the generated probe through the same output FIFO/stage as ANC.
- ADC pops reserve a pending transaction, and inactive input frames are
  drained. Playback FIFO starvation at a stereo-frame boundary reports a
  sticky playback underflow while the serializer holds the last sample.
- FIFO full detection allows all four advertised entries.
- I2S TX captures both channels at a single stereo-frame boundary.
- Frame/saturation counters edge-detect synchronized audio pulses instead
  of counting each high PL cycle. DAC count measures physical stereo frames.
- Mute clears the stored output sample, preventing an old probe from
  reappearing when ANC starts. Ramp step zero selects fixed gain; the
  registered gain becomes effective on the following output update.
- A stalled capture beat remains stable; new results are dropped and counted.
  Each live capture packet is one 64-bit frame with TLAST asserted.
- Clock loss, FIFO faults, missing ADC frames, processing timeout, and
  watchdog expiry drive a sticky fault monitor and output mute. Disable
  the live session to clear its fault state; restart only after fixing the cause.

The existing capture packing is contiguous, not slotted: y/probe in bits
23:0, error/mic in bits 47:24, and 16 zero bits in 63:48 (fxlms_live_stream.sv's
`rec_reg` concatenation) -- unlike the newer MODE=3 playback path
(i2s_playback_stream.sv), which does use two 32-bit-aligned slots. The
userspace raw-file format remains native-endian signed 32-bit `{e,y}` pairs.
Software uses one-frame S2MM transfers to match the packet format and
validates returned byte count.
This simple capture implementation may drop many frames under Linux load;
the drop count is observable and audio never waits for recording.

## Additional register interface

The existing 0x00–0x58 map is preserved.

| Offset | Name | Semantics |
|---|---|---|
| 0x5c | ID_ENABLE | Bit 0; writable only while replay is disabled and idle; 1 selects ID for the next live session |
| 0x60 | ID_COMPLETED | Number of finished ID samples in the current ID session; resets on new ID session |
| 0x64 | SHAT_READ_ADDR | Tap index for readback; valid indices 0–749 |
| 0x68 | SHAT_READ_DATA | Sign-extended Q1.23 coefficient; read only while stopped/idle; out-of-range address returns zero |
| 0x6c | WATCHDOG_CYCLES | PL clocks between heartbeats; zero disables watchdog; software uses 160,000,000 at 80 MHz |
| 0x70 | HEARTBEAT | Write with byte 0 enabled to restart watchdog timer |
| 0x74 | LIVE_FAULTS | Bits 0 clock loss, 1 FIFO fault, 2 frame/processing timeout, 3 watchdog; cleared by disabling live session |
| 0x78 | RECORD_SOURCE | Bit 0 selects raw I2S RX `{right,left}` frames for the recorder instead of the legacy `{e,y}` tap |
| 0x7c | LOOPBACK_CTRL | Bit 0 enables MODE=3 RX-to-TX loopback; bit 1 selects error/right (0 selects reference/left), duplicated to both TX channels |

The frame timeout is 7,000 PL clocks; processing timeout is 3,333 clocks.
The mute decision crosses into the audio domain through synchronizers.
An already latched I2S word can finish; tests check zero at subsequent
complete frame boundaries. A stopped clock cannot finish a serial frame.

`sw/phase5_live_test.c` adds:

```sh
make -C sw phase5_live_test
sudo ./sw/phase5_live_test identify -o shat_hex.txt -n 2 -g 8388607 -l 8388607
```

This command requires an external digital plant or actual secondary path;
it does not emulate a plant in the FPGA. For physical tests use the existing
connection plan and conservative gain. The exported path includes the
configured gain and transport delay: ANC must use the same gain/routing.
The command stops and mutes before exporting all 750 taps. Other live tools
now reset before loading coefficients, send watchdog heartbeats, and mute
on exit/error. A full reset still clears learned coefficients; the in-core
ID-to-ANC preservation path is exercised by the RTL testbench.

## Artifacts and acceptance scope

Results are in `sim/phase5_results/{smoke,full}/` (ignored generated files):

- `run_status.json`: current runner status and scope; nonzero shell exit on failure.
- `summary.json`: MATLAB mismatch counts, ID error, held-out prediction, and reduction.
- `vectors/manifest.json`, vector hashes, source hashes, revision, and dirty diff.
- `id_*.log`, `units.log`, and scenario-specific `serial.log` files.
- `serial_*/serial_anc.csv`, `serial_shat.csv`, `reference.mat`, `convergence.png`.
- `serial_tone/reid_anc.csv` and `reid_shat.csv` for path-reversal recovery.

Full-run gates are zero arithmetic mismatches, no nominal audio-frame loss,
ID NMSE at most -30 dB, held-out prediction improvement at least 25 dB,
and tonal ANC reduction at least 10 dB. White-noise ANC is an arithmetic
characterization test: the existing small ANC step size does not yield
10 dB broadband convergence in two seconds. Smoke tests check correctness
but do not claim converged quality.

The PS model does not implement DDR or vendor AXI DMA. Production-top
simulation therefore checks register/routing integration, not DDR DMA
completion. Remaining hardware gates are vendor DMA/VIP or board capture,
Vivado timing/CDC reports, MMCM/codec clock measurement, electrical and
analog loopback, a 30-minute run, and the acoustic demonstration. The broader
plan's multi-seed/noisy/non-cancellable performance sweeps remain extensions
to this deterministic acceptance suite; they are not included in its PASS.

## Recorded simulation results

The full consolidated suite passed on 2026-09-11 with Xcelium 24.03-s001:

| Check | Result |
|---|---|
| Main `sim/run_x` regression | 48,000 ANC samples; zero y/e mismatches; 2,627 clocks/sample |
| Six direct ID plants, 48,000 samples each | Zero integer mismatches; maximum 3,070 core clocks |
| Nonzero direct-ID path error | -47.4 to -57.3 dB NMSE |
| Phase 3 and Phase 4 shared-core compatibility | 48,000 samples each, zero mismatches |
| White-noise serial ID/ANC | 96,000 accepted/completed transactions; zero MATLAB y/e mismatches |
| Tonal ANC with RTL-learned path | 18.241 dB reduction; zero MATLAB y/e mismatches |
| Tonal ANC with known path | 18.252 dB reduction; zero MATLAB y/e mismatches |
| Learned effective-path error / held-out prediction | -56.516 dB NMSE / 56.583 dB prediction improvement |
| Path reversal, fresh ID, and recovered ANC | 19.309 dB reduction; -56.627 dB NMSE; MATLAB comparison passed |
| Longest serial transaction | 3,071 clocks; no nominal FIFO faults |
| Intentional recording stall | 19 dropped new captures, stable pending beat, uninterrupted audio |
| Units, registers, integrated top, independent I2S patterns | PASS |

The white-noise run's -0.012 dB reduction is reported as characterization,
not a broadband cancellation pass. Its arithmetic and identification pass.
These numbers refer to the generated full-suite artifacts, not a bitstream
or physical codec run.
