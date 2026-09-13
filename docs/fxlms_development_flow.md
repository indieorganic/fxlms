# FxLMS ANC Development Flow

## Purpose and current state

This document is the project-wide guide for developing and verifying the
fixed-point FxLMS active-noise-cancellation system. It connects the MATLAB
reference, SystemVerilog implementation, FPGA platform, PetaLinux software,
and the live I2S/acoustic path.

The project uses a 24 kHz default configuration with a 750-tap secondary
path and a 1050-tap controller. The numerical format is signed Q1.23:

```text
real value = signed_integer / 2^23
range      = -1.0 through 1.0 - 2^-23
```

Phases 1–4 establish the reproducible digital platform, DMA transport,
deterministic FxLMS replay, and digital closed loop. Phase 5 adds full-duplex
I2S, clock-domain crossing, live secondary-path identification, output safety,
and the route to a codec and acoustic demonstration. The complete deterministic
Phase 5 simulation flow is implemented and passing; FPGA timing, codec,
electrical, and acoustic tests remain hardware gates.

The most detailed supporting documents are:

- [Design and verification review](design_verification_review.md)
- [FPGA verification platform](fpga_fxlms_verification_platform_plan.md)
- [Phase 4 digital closed loop](phase4_digital_closed_loop_plan.md)
- [Phase 5 I2S and codec plan](phase5_i2s_codec_plan.md)
- [Phase 5 synthetic verification](phase5_synthetic_verification.md)
- [ZU15MINI and Pmod I2S2 connection plan](zu15mini_fl1010_pmod_i2s2_connection_plan.md)

## System flow

The system has one fixed-point core and three mutually exclusive stream modes:

```text
MATLAB vectors / DMA replay ───────┐
                                   │
reference + disturbance + FIR ────┼─> stream router -> shared FxLMS core
                                   │                              │
I2S ADC -> CDC FIFO -> live mode ─┘                              v
                                                        gain/limiter/mute
                                                                  │
                                                        CDC FIFO -> I2S DAC
```

The shared core receives an accepted sample only when it is idle. The wrapper
latches all fields belonging to that sample and waits for completion. The
live mode is paced by the audio LRCK frame, while replay and digital closed
loop are paced by AXI-stream traffic.

The live loop contains a real scheduling delay. The output transmitted by the
DAC is the input to the external secondary path, and the resulting microphone
frame returns later through I2S RX, an asynchronous FIFO, and the PL clock
domain. The identified path therefore includes output gain, serial transport,
buffering, and the external path delay. Coefficients must not be compared to
the bare loudspeaker/room impulse response without accounting for that delay.

## Algorithm

### Secondary-path identification

During identification, a broadband probe `u[n]` is applied to the output path.
The core stores the most recent probe samples in `u_hist` and updates the
estimated secondary path `shat`:

```text
zhat[n] = dot(shat, u_hist)
eid[n]  = mic[n] - zhat[n]
power   = epsilon + sum(u_hist[k]^2)
gain    = mu_id / power
shat[k] = sat24(shat[k] + gain * eid[n] * u_hist[k])
```

The RTL uses a 64-bit sequential divider and a wide normalized gain. The
current optimized implementation computes the path dot product and probe
power concurrently on two registered MAC lanes. Its final ID increment uses
round-to-nearest, ties toward positive infinity, which removes the systematic
negative coefficient bias seen with a final arithmetic truncation.

Identification starts with a clean probe history and zero `shat`. It reports a
one-cycle `id_done` pulse for each finished sample and exposes a completed
sample counter and stopped-state coefficient readback.

### FxLMS control

For each ANC reference sample:

```text
y[n]  = dot(w, x_hist)
xf[n] = dot(shat, recent x samples)
e[n]  = d[n] - S(z) * y[n]
w[k] = sat24(w[k] + mu_anc * e[n] * xf_hist[k])
```

`y[n]` is the controller output. In digital closed loop, an on-chip FIR
computes `S(z) * y[n]`. In live mode, the physical codec, amplifier,
loudspeaker, room, and microphones perform that operation. The core's
`err_valid` handshake allows the digital FIR to take multiple cycles before
the ANC update begins; replay and live mode tie it high because their error
sample is already latched.

All products use signed 48-bit or wider intermediates, arithmetic Q23 shifts,
and saturation at the same operation boundaries as the reference model. The
controller update remains the plain FxLMS law; the optional normalized-FxLMS
MATLAB branch is not implemented in the active RTL.

## RTL implementation

The active implementation is organized as follows:

| Block | Responsibility |
|---|---|
| `anc_fxlms_24k_bram.sv` | Identification and ANC FSM, history memories, shared MAC lanes, divider handshake, coefficient state |
| `nlms_gain_div_q23.sv`, `udiv64_seq.sv` | Wide normalized ID gain calculation |
| `fxlms_core_arbiter.sv` | Selects replay, digital closed loop, or live requests for the shared core |
| `fxlms_replay_stream.sv` | Phase 3 AXI-stream replay wrapper |
| `secondary_path_fir.sv`, `fxlms_closed_loop_stream.sv` | Phase 4 programmable digital plant and feedback wrapper |
| `audio_clk_gen.sv`, `i2s_rx.sv`, `i2s_tx.sv` | Audio clock framing and 24-bit I2S serialization |
| `audio_cdc_fifo.sv` | Gray-pointer asynchronous FIFO carrying complete ADC/DAC samples |
| `fxlms_live_stream.sv` | Phase 5 live ID/ANC scheduling and recording tap |
| `audio_output_stage.sv` | Fixed gain, ramp, limiter, mute, and duplicated mono DAC output |
| `audio_fault_monitor.sv` | Clock, FIFO, deadline, and watchdog fault latching |
| `axi_control_regs.sv` | AXI-Lite configuration, status, ID enable, coefficient readback, and watchdog registers |
| `fpga_top.sv` | PS/PL integration, mode router, I2S pins, diagnostics, and safety mute |

The core enforces legal parameters at elaboration: Q1.23 data, even controller
length, and `CTRL_LEN >= PATH_LEN`. The current live path runs from the 80 MHz
AXI/FxLMS `pl_clk` and uses the X6 100 MHz differential oscillator for an audio
MMCM. Its RX clock is ~24.57265 MHz (LRCK ~23.9967 kHz) and its TX clock is
~49.14530 MHz (LRCK ~47.9935 kHz), with an exact 2:1 relationship. MODE=3 WAV
playback uses this normal RX/TX path; MODE=3 direct loopback uses the separate
~22.59 MHz standalone engine (~44.1 kHz LRCK). MMCM timing and frequency still
require Vivado and board validation.

The live output path has a single safety mute point. Clock loss, FIFO fault,
missing audio frames, processing timeout, or watchdog expiry reaches that
point through synchronized fault signals. Empty FIFO polling is not itself a
fault; a missing frame at its required deadline is.

## MATLAB and vector generation

The historical bit-true reference flow is:

```matlab
cd matlab
stats = gen_fxlms_online_path_id_bittrue_fs_fixed_v2(24000, ...
    'matlab_out_bittrue_fixed_v2_24k', true, false);
results = sweep_fxlms_online_path_id_bittrue_fs_fixed_v2;
```

This creates decimal and hexadecimal Q1.23 streams for probe, microphone,
estimated path, reference, desired signal, controller output, filtered-x,
residual, and final coefficients. The sample-rate sweep currently covers 8,
16, and 24 kHz.

The Phase 5-specific generator is:

```matlab
gen_phase5_synthetic_vectors('sim/phase5_results/full/vectors', 48000, 750, 1050)
```

It records seeds, clock settings, tap lengths, hashes, and integer
intermediates. It generates six bounded impulse responses: zero, direct gain,
delayed gain, signed sparse echoes, a decaying sinusoid, and a tail tap. It
also creates seeded probe noise and a tonal reference. The independent delayed
model in `phase5_live_reference.m` is used to compare the serial closed loop;
`analyze_phase5_synthetic.m` writes machine-readable results and quality
metrics.

## Development phases

### Phase 1: PS/PL foundation

Create a reproducible Vivado block design for the Zynq UltraScale+ PS, expose
the PL clock/reset and AXI control path, and boot PetaLinux. Verify scratch,
version, and interrupt/register access before adding audio traffic.

### Phase 2: DMA and frame transport

Use the 64-bit frame format:

```text
bits 23:0   channel 0 signed Q1.23
bits 31:24  channel 0 flags/zero
bits 55:32  channel 1 signed Q1.23
bits 63:56  channel 1 flags/zero
```

Verify DDR-to-PL-to-DDR loopback, short final buffers, reset recovery, and
AXI-stream backpressure. The live recording path remains non-blocking and
counts dropped capture frames.

MODE=3 direct RX-to-TX loopback is a separate diagnostic stream: it uses
32-bit AXI words with a 24-bit sample payload, bypasses DMA playback, and
duplicates the selected microphone channel to both DAC channels.

### Phase 3: deterministic replay

Load MATLAB `shat`, replay reference/error frames through DMA, and compare
every `y` and `e` integer. Use `sim/run_x` as the baseline regression. This
phase isolates the core and stream protocol from secondary-path uncertainty.

### Phase 4: digital closed loop

Load a programmable `s_test`, send `x` and `d`, calculate `e = d - S_test*y`
inside PL, and feed it back through `err_valid`. Verify the standalone FIR,
the closed-loop wrapper, the shared-core router, and the FPGA/VIP DMA path.

### Phase 5: I2S and live path

Bring up clocks, serial framing, ADC/TX, CDC FIFOs, muted output, and direct
loopback in that order. Run synthetic pin-level ID/ANC before connecting the
codec. Then run line-level codec loopback, conservative live identification,
coefficient export/readback, muted ANC monitoring, controlled gain ramp, and
finally live ANC. Keep the limiter and watchdog enabled throughout.

## Verification ladder

The project uses progressively more realistic tests:

1. Fixed-point helper and parameter checks.
2. Standalone FIFO, limiter, fault monitor, I2S RX/TX, and AXI-Lite tests.
3. Direct core ID with generated impulse responses and exact intermediate checks.
4. Phase 3/4 shared-core compatibility against existing MATLAB vectors.
5. Independent serial I2S model with noninteger clock phase and atomic stereo checks.
6. End-to-end synthetic live ID, learned-path ANC, known-path ANC, path reversal,
   re-identification, capture stalls, watchdog mute, and recovery.
7. FPGA vendor/VIP and DDR/DMA integration.
8. Physical clock/electrical/codec loopback and 30-minute endurance.
9. Controlled acoustic secondary-path identification and live ANC demonstration.

Run the deterministic implementation with:

```sh
./sim/run_phase5_synthetic.sh smoke
./sim/run_phase5_synthetic.sh full
```

The full result currently records zero `y`/`e` mismatches, direct-ID NMSE
between -47 and -57 dB for nonzero plants, 56.6 dB held-out prediction
improvement, 18.24 dB tonal ANC reduction with RTL-learned coefficients,
19.31 dB after path reversal and re-identification, and 3,071 clocks for the
longest serial transaction. `./sim/run_phase5_units.sh` covers the focused
unit, register, top-level, compatibility, and I2S tests.

The required legacy check remains:

```sh
cd sim
./run_x
```

It currently reports zero mismatches over 48,000 MATLAB ANC samples and
2,627 clocks per sample. Xcelium may report site-library path warnings and
FSDB writer-version warnings; they are environmental and do not change the
comparison result.

## Software and hardware handoff

`sw/phase5_live_test.c` provides clock check, muted monitoring, recording,
live ANC, and generated-probe identification. The additional Phase 5 control
registers are:

| Offset | Purpose |
|---|---|
| `0x5c` | Live identification enable |
| `0x60` | Completed identification samples |
| `0x64` / `0x68` | `shat` read address/data |
| `0x6c` | Watchdog interval in PL clocks |
| `0x70` | Heartbeat |
| `0x74` | Sticky live fault bits |
| `0x78` | Raw I2S RX recording source select |
| `0x7c` | Live RX-to-TX loopback enable and channel select |

For repeatable listening checks, `sw/phase5_synthetic_wav` streams manifest-listed
`x[n]`/`d[n]` vectors through the FPGA digital closed-loop path and writes a
`<pattern>_before.wav` disturbance file plus a `<pattern>_after.wav` residual
file. Its invocation and manifest format are documented in
`sw/README_phase5_synthetic_wav.md`.

The target-side I2S file utility is `sw/i2s_wav_tool`: `play` sends a 24 kHz
PCM WAV through the FPGA I2S TX serializer, while `record` captures an exact
number of I2S RX frames into two mono WAVs (one per microphone channel) from
a single capture pass. See `sw/README_i2s_wav_tool.md` for the channel
mapping and UIO options.

The physical setup follows the Pmod I2S2 connection document: 1.8 V FPGA
FMC side, 3.3 V FL1010-V expansion side, JP1 in slave mode, X6-referenced
approximately 24 kHz RX/48 kHz TX live I2S (or the separate ~44.1 kHz direct
loopback engine), and powered line-level microphone preamplifiers. Start
with DAC zero and mute asserted. Verify clock frequencies and pin framing,
then DAC/ADC channel mapping, direct loopback, muted FxLMS monitoring, path
identification, and only then controlled acoustic ANC.

Before calling Phase 5 a hardware pass, record the Vivado timing/CDC reports,
MMCM frequency error, DMA/VIP result, codec line-loopback captures, fault and
frame counters, coefficient export, gain/limiter settings, and the duration
and outcome of the endurance and acoustic tests. A deterministic simulation
pass is necessary evidence for the digital implementation, but it does not
replace those physical measurements.
