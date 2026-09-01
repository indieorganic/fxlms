# Phase 5: I2S and Codec — Design Plan

## Status

Not started. This is a design plan only — no RTL or software has been
written against it yet.

## Objective

Implement Phase 5 from `docs/fpga_fxlms_verification_platform_plan.md`
(sections 4.3 and 13): close the ANC loop acoustically, through a real codec,
amplifier, loudspeaker, and pair of microphones, instead of any digital
replay or digital-plant model. This is the demonstration phase — Phase 3 and
Phase 4 (both now hardware-verified, tags `PHASE3_PASS`/`PHASE4_PASS`) proved
the FxLMS datapath and its adaptive update are bit-exact; Phase 5 proves the
whole system works against a real, uncertain acoustic secondary path.

The electrical/physical design is **already fully specified** in
`docs/zu15mini_fl1010_pmod_i2s2_connection_plan.md` (pin assignment, board
jumpering, power, I2S framing, clock ratios, bring-up procedure, safety
requirements) and its XDC constraints are **already checked into**
`fpga/audio_dma/audio_dma.srcs/constrs_1/new/fpga_top.xdc`. This plan does
not repeat that document; it covers what is still missing to make those pins
do something: the RTL modules, the control-register additions, the stream
router integration, and the software/verification plan to get from "pins are
constrained" to "live ANC demo," following the same coexistence pattern
established for Phase 4 (`docs/phase4_digital_closed_loop_plan.md`).

## Prerequisite: a stale timing exception to clean up first

`fpga_top.xdc` currently contains:

```tcl
set_multicycle_path 2 -setup \
    -from [get_cells -hierarchical *phase3_replay_i/core/idx_reg*] \
    -to   [get_cells -hierarchical *phase3_replay_i/core/w_ctrl_reg*]
set_multicycle_path 1 -hold \
    -from [get_cells -hierarchical *phase3_replay_i/core/idx_reg*] \
    -to   [get_cells -hierarchical *phase3_replay_i/core/w_ctrl_reg*]
```

Neither `idx_reg` nor `w_ctrl_reg` exist in `anc_fxlms_24k_bram.sv` anymore
(current signals are `idx` and `w_ctrl` — no `_reg` suffix), and the nested
combinational multiply this exception was written to protect (`w_ctrl[k] +=
MU*(err_in*xf_hist[addr])` computed in one cycle) was exactly what the
two-shared-MAC refactor (`docs/two_shared_macs_fxlms_plan.md`) restructured
into two registered MAC stages. `get_cells -hierarchical` on a non-matching
pattern returns an empty set, so this constraint is a **silent no-op** today
— Vivado accepts it, logs a non-fatal warning, and applies no exception at
all. It is currently harmless only because the path it meant to protect no
longer exists in that form; it also no longer documents anything true about
the design.

Remove it before Phase 5's first synthesis run, rather than carrying it
forward or trying to "fix" the cell names — the registered MAC datapath
introduced by the refactor does not need a multicycle exception on this path
(each MAC lane is already a single registered multiply with its result
consumed one cycle later, which is ordinary single-cycle timing). Confirm
this by checking Vivado's timing report shows no `idx`-to-`w_ctrl` violation
without the exception, as part of Phase 5's first synthesis/implementation
run (this is a pure cleanup step, independent of the rest of this plan, and
could be done any time before then).

## Scope: what Phase 5 actually adds

Everything electrical (pins, voltage domains, jumpers, translator, physical
safety procedure) is done. What's missing is the RTL and control-register
layer between those pins and the existing FxLMS core/stream-router
infrastructure:

1. An audio clock domain (MCLK/BCLK/LRCK) — genuinely separate from `pl_clk`
   (see "Clocking" below), requiring real CDC, unlike anything Phase 3/4
   needed.
2. I2S ADC receiver and DAC transmitter, each in the audio clock domain.
3. Atomic-frame CDC into and out of `pl_clk`, matching the "atomic latching"
   requirement `docs/fpga_fxlms_verification_platform_plan.md` section 7
   calls out (`x_in`/`err_in` must not be sampled mid-change).
4. A third coexisting mode (`fxlms_live_stream.sv`) in the stream router,
   parallel to `fxlms_replay_stream`/`fxlms_closed_loop_stream`, but driven
   by the *audio* clock's frame cadence rather than DMA `tvalid` — a real
   architectural difference from Phase 3/4, covered below.
5. Output gain/limiter/mute/ramp logic and the safety-critical mute-on-fault
   behavior the connection plan's section 13 requires.
6. Control/status registers: audio enable, clock-lock, channel swap/invert,
   gain, mute/ramp, limiter threshold, frame/FIFO/saturation counters, peak
   meters — extending `axi_control_regs.sv` again, same pattern as Phase 4's
   `DPLANT_COEF_ADDR`/`DATA`/`MODE` additions.
7. Software: register-level control (mute, gain, enable) plus optional
   DMA-based recording of the live stream, reusing the existing DMA/UIO
   plumbing rather than adding new infrastructure.

## Clocking, and a real-time budget problem this phase actually has to solve

**`pl_clk` is 60 MHz today, not 100 MHz.** The Phase 4 plan and the
two-shared-MAC as-built notes both estimated cycle budgets against a 100 MHz
assumption (`PSU__CRL_APB__PL0_REF_CTRL__FREQMHZ` in
`fpga/audio_dma/audio_dma.srcs/sources_1/bd/design_1/design_1.bd` is
actually configured to `60`, and it is the only PL reference clock enabled —
`pl_clk` drives AXI-Lite, DMA, and the FxLMS core with nothing else in
between). That assumption was silently wrong for the whole project so far;
it happened not to matter for Phase 3/4 (see below) but it matters a great
deal for Phase 5.

### Why this didn't break Phase 3/4, and why it does break Phase 5

Phase 3 and Phase 4 are **software/DMA-paced**, not hard-real-time: a sample
is only "late" in the sense that the userspace tool waits a little longer
for `dma_transfer()` to report `IDLE`. There is no external clock forcing a
new sample to arrive every 4167 cycles, so the 100 MHz-based budget
estimates in `docs/phase4_digital_closed_loop_plan.md` and
`docs/two_shared_macs_fxlms_plan.md`, while numerically based on the wrong
clock, never caused an actual failure — both phases passed on real
hardware (`PHASE3_PASS`, `PHASE4_PASS`) regardless.

Phase 5 is different: LRCK is a real, continuously-running external
deadline. At the actual 60 MHz `pl_clk`, the budget for 24 kHz is:

```text
60,000,000 Hz / 24,000 Hz = 2,500 cycles/sample
```

The two-shared-MAC refactor's own measured ANC cost — **2627 cycles**,
average, for `ANC_DOT` + `ANC_ERR_WAIT` + `ANC_ERR` + `ANC_UPDATE` alone (no
digital-plant FIR needed in live mode, since `err_valid` is tied high the
same way Phase 3 ties it) — already **exceeds** that 2500-cycle budget,
before counting any of Phase 5's own added latency (CDC synchronizer
delay, `audio_output_stage.sv`, I2S serialization). **The current core
cannot sustain genuine 24 kHz live audio at the FPGA's actual clock
configuration.** This is the single most load-bearing finding in this
revision — it blocks Phase 5's exit criterion outright until resolved, and
should be resolved before investing in the RTL below, not discovered during
hardware bring-up.

This does not retroactively invalidate anything already shipped: Phase 3/4
correctness was never a function of clock frequency (`sim/run_x`'s
bit-exactness is cycle-count-independent, and DMA pacing absorbs whatever
the real cycle count is). It only means Phase 5 needs one of the following,
decided explicitly rather than discovered by dropped samples on the bench:

1. **Raise `pl_clk`** (recommended default). This is a PS0 IP
   reconfiguration (`PSU__CRL_APB__PL0_REF_CTRL__FREQMHZ`) plus a fresh
   implementation run to confirm timing closure — not yet done, and not
   something this plan can certify without an actual Vivado run. The
   two-shared-MAC refactor's whole point was to ease the timing-critical
   path (breaking nested combinational multiplies into registered MAC
   stages), so there is real reason to expect more headroom than the
   pre-refactor core had, but "expect" is not "confirmed." The bare
   minimum to fit ANC alone with zero margin is `2627 × 24,000 ≈ 63.1 MHz`;
   target something with real margin instead — 100 MHz (matching what the
   Phase 4/two-shared-MAC docs already assumed, giving ~4167-cycle budget,
   ~37% headroom over the 2627-cycle core cost for CDC/output-stage
   overhead) is a reasonable target, subject to confirming it actually
   closes timing post-refactor.
2. **Lower the live sample rate.** At 60 MHz, 16 kHz gives a 3750-cycle
   budget (comfortable) and 8 kHz gives 7500 (very comfortable) — both
   already-supported rates in
   `docs/fpga_fxlms_verification_platform_plan.md` section 8's clock table.
   This trades audio bandwidth for zero PS/timing risk, at the cost of a
   less impressive demo bandwidth and a different `PATH_LEN`/`CTRL_LEN`
   tuning (the MATLAB reference and hardware-verified vectors are all at
   24 kHz today, so this also reopens the "regenerate reference vectors"
   question that Phase 3/4 avoided by design).
3. **Accept a defined deadline-miss policy** (hold last output, or mute) —
   the connection plan already requires a deadline monitor and timeout-mute
   behavior for occasional lateness, but that is a fault-tolerance
   mechanism for rare misses, not a substitute for meeting the deadline on
   the large majority of samples; running structurally over budget every
   sample would mean near-continuous muting, not real ANC. Not recommended
   as the primary fix.

This plan proceeds assuming option 1 (raise `pl_clk`) as the working
default, since it is the only option that doesn't also force a
data-vector/sample-rate change elsewhere in the project, but **this is an
open decision that should be confirmed — with an actual post-refactor
timing report — before RTL implementation starts**, the same way Phase 4's
coexistence-vs-replacement question was flagged before being resolved at
implementation time.

### Audio master clock generation

Independent of which `pl_clk` frequency Phase 5 lands on, it is not an
integer multiple of the required audio clocks
(`docs/zu15mini_fl1010_pmod_i2s2_connection_plan.md` section 6: 6.144 MHz
MCLK / 1.536 MHz BCLK / 24 kHz LRCK for a 24.576 MHz source) — neither
60/6.144 ≈ 9.77 nor 100/6.144 ≈ 16.28 is an integer. A fully synchronous
strobe-divider off `pl_clk` (the trick that keeps Phase 3/4 single-clock)
cannot produce these ratios cleanly regardless. The audio clock genuinely
must come from a separate clock domain, confirming
`docs/fpga_fxlms_verification_platform_plan.md` section 5.1's "keep audio
clocks in separate clock domains and cross streams using asynchronous
AXI-stream FIFOs" — real CDC is unavoidable here, unlike anywhere in Phase
3/4.

Recommended default: a Vivado Clocking Wizard (MMCM) driven by `pl_clk0`
(at whichever frequency it ends up configured to per the decision above),
generating the 24.576 MHz audio source internally — self-contained, no
dependency on the board's Si5338 programming or I2C sequencing, which is not
otherwise resolved anywhere in this repo (`fpga_fxlms_verification_platform_plan.md`
only mentions the Si5338 as an XDC signal, never configures it). The
connection plan itself lists this as its second-choice option and flags
"after confirming the generated frequency error" — do that confirmation
(MMCM `CLKOUT` frequency-synthesis report, or a simulation-time counter
comparing generated LRCK edges against a golden 24 kHz reference over a long
window) as part of implementation, not as a precondition to this plan.
Fall back to the Si5338 or an external oscillator only if the MMCM's
frequency error proves unacceptable for the codecs' tolerance (CS5343/CS4344
datasheets specify this; not yet checked).

`audio_clk_gen.sv` divides the MMCM's 24.576 MHz output down to MCLK (÷4),
BCLK (÷16), and LRCK (÷1024), and produces a `clk_locked` status bit (MMCM
`LOCKED` output, synchronized into `pl_clk`) exposed in a new status
register — the connection plan's bring-up procedure starts with a
clock-only test, and software needs a way to confirm lock before trusting
anything downstream.

## New RTL modules

- **`audio_clk_gen.sv`**: MMCM instantiation + strobe dividers, in the audio
  clock domain. Outputs `i2s_*_mclk/bclk/lrclk` (driving the XDC-constrained
  top-level ports directly) and a `pl_clk`-domain-synchronized `clk_locked`.
- **`i2s_rx.sv`**: I2S deserializer in the audio clock domain, per the
  connection plan section 7 framing (MSB one BCLK after LRCK edge, sample on
  BCLK rising edge). Produces one atomic stereo frame
  (`adc_left_q23`/`adc_right_q23`) per LRCK period with a single-cycle
  `frame_valid` pulse, still in the audio clock domain.
- **`i2s_tx.sv`**: I2S serializer, audio clock domain, transmit data changes
  on BCLK falling edges per the same framing spec. Accepts one
  `dac_left_q23`/`dac_right_q23` pair per LRCK period, latched atomically
  (must not require the value to hold stable for the whole frame from the
  `pl_clk` side — it is registered into the audio domain once and held
  internally for the frame's duration).
- **`audio_cdc_fifo.sv`** (×2, one per direction): small asynchronous
  FIFOs (Vivado `xpm_fifo_async` or an equivalent hand-written
  Gray-code-pointer async FIFO) carrying complete atomic frames across the
  `audio_clk`↔`pl_clk` boundary — not raw ADC/DAC bits. This is the one new
  piece of genuinely tricky RTL in this phase; keep it as a narrow,
  independently-testable module (feed it back-to-back frames at the audio
  side, verify the `pl_clk` side sees the same sequence, including under
  simulated `pl_clk`/`audio_clk` ratio jitter) before wiring it into
  anything else — same isolate-then-integrate discipline used for
  `secondary_path_fir.sv` in Phase 4.
- **`fxlms_live_stream.sv`** (new wrapper, parallel to
  `fxlms_replay_stream.sv`/`fxlms_closed_loop_stream.sv`): its own
  `anc_fxlms_24k_bram` instance (see "Core sharing" below), fed by the
  CDC'd ADC frame (`x_in` = left/reference, `err_in` = right/error) with
  `err_valid` tied high — a live microphone reading is available
  synchronously with the frame, unlike Phase 4's digital-plant FIR, so this
  is architecturally closer to Phase 3's core usage than Phase 4's. Output
  `y_out` feeds the gain/limiter/mute stage, then the DAC-side CDC FIFO,
  duplicated to both `dac_left_q23`/`dac_right_q23` per the connection
  plan's mono-to-stereo duplication.
- **`audio_output_stage.sv`**: gain (Q1.23 multiply + saturate), soft-limiter
  (clamp with a sticky saturation counter), mute (hard zero, registered,
  combinational-priority over gain/limiter so a mute command takes effect
  the same cycle regardless of what else is happening), and a linear gain
  ramp (for the "ramp output gain gradually" step in the connection plan's
  bring-up section 12.8) — all between `fxlms_live_stream`'s `y_out` and the
  DAC-side CDC FIFO. This is also the block that must force digital zero on
  any fault (clock unlock, FIFO overflow/underflow, FxLMS timeout, software
  watchdog expiry), per connection-plan section 11/13 — implement that as
  one `force_mute` OR-reduction input, registered ahead of the mute mux, so
  every fault source shares one enforcement point instead of each module
  needing its own mute logic.

### Core sharing vs. a third core instance

Phase 4 already flagged running two `anc_fxlms_24k_bram` instances
side-by-side as a real resource cost, accepted because it fit comfortably.
Phase 5 raises the same question again, sharper: a third full instance (BRAM
for five 750/1050-entry memories plus the two-shared-MAC datapath, ×3 total
across Phase 3/4/5) versus sharing.

Unlike Phase 3 vs. Phase 4, Phase 3/4/5 are **mutually exclusive by
construction** — `MODE` already selects exactly one active path, and the
inactive wrappers are already gated to idle (`docs/phase4_digital_closed_loop_plan.md`'s
router pattern). That means a single shared core instance, with its
`x_in`/`err_in`/`sample_tick`/`err_valid` inputs muxed from whichever
wrapper is currently selected by `MODE` and its `y_out`/`y_valid` outputs
broadcast to all three (only the selected one acts on them), is structurally
sound — the core has no notion of "which wrapper," only of one sample
transaction at a time, and `MODE` never changes mid-transaction (same
assumption Phase 4's router already relies on for `coef_load`, which is
already broadcast to both cores today).

This is the same category of coexistence-vs-resource-cost decision Phase 4
flagged and resolved via explicit user confirmation before implementation —
worth deciding the same way here rather than defaulting silently, since it
changes the shape of `fpga_top.sv`'s router (a mux-into-one-core rewire vs.
a third parallel instance) and is a meaningfully bigger resource swing this
time (three ~750-tap cores is a lot of DSP/BRAM on a part this plan has not
yet run a utilization report against). Recommend evaluating current
post-Phase-4 utilization first (`report_utilization` on the existing
two-core bitstream) before deciding — if headroom is ample, a third instance
keeps the router simple and the modules independently testable exactly like
Phase 4's; if not, shared-core is the fallback with no available alternative.

## Stream router changes

`MODE` (`axi_control_regs.sv` offset `0x24`) widens from 1 bit to 2 bits:
`0` = Phase 3 replay (unchanged), `1` = Phase 4 closed loop (unchanged), `2`
= Phase 5 live I2S. Backward-compatible by construction — existing software
writing `0`/`1` sees no change.

In live mode, **the audio clock's LRCK cadence is the sample clock**, not
DMA `tvalid`/`tready` — a real architectural difference from Phase 3/4,
where DMA paces every sample. `fpga_top.sv`'s router therefore needs two
independent things gated by `MODE==2`, not one:

1. The `dma_mm2s_tready`/`dma_s2mm_tdata/tvalid` mux, exactly like
   Phase 3/4's pattern, but now optional — live mode does not require DMA
   traffic to run at all (the DAC/ADC path is self-paced by LRCK). DMA in
   this mode is purely for **recording**: tap the same `y[n]`/`e[n]` (here,
   `err_in` = the error-mic sample) beats that already exist for capture,
   already-CDC'd into `pl_clk`, into `dma_s2mm_tdata` if and only if
   software has armed a capture (reuse `replay_enable`, or add a dedicated
   `RECORD_ENABLE` bit — a dedicated bit is clearer, since "replay" is not
   the right name for a live-audio recording toggle).
2. Recording must **never** apply backpressure to the live audio path — an
   un-drained DMA capture FIFO must drop (and count, in a new
   `CAPTURE_DROP_COUNT` status register) rather than stall `i2s_rx`/the core.
   This is the same principle as the connection plan's fault-tolerance
   requirements, applied to the one new failure mode Phase 5 introduces:
   software not keeping up with real-time audio.

Playback (feeding a WAV file to the DAC via DMA `MM2S` instead of the live
ADC) is listed in the platform plan's `fxlms_test replay`/general "playback"
language but is not required for the Phase 5 exit criterion (a live
acoustic ANC demonstration) — treat it as an explicit follow-up, not part of
this plan's scope, to keep Phase 5 focused on the actual demo path.

## Control registers

Extend `axi_control_regs.sv` past the current highest offset (`0x24`,
`MODE`):

| Offset | Register |
|---|---|
| `0x28` | `AUDIO_ENABLE` — bit 0: enable `audio_clk_gen`/I2S RX/TX (kept separate from `REPLAY_ENABLE`/`MODE` so the clock can be brought up and confirmed locked *before* selecting `MODE=2`, matching the connection plan's staged bring-up) |
| `0x2c` | `AUDIO_STATUS` — read-only: bit 0 `clk_locked`, bit 1 ADC FIFO overflow (sticky), bit 2 ADC FIFO underflow (sticky), bit 3 DAC FIFO overflow (sticky), bit 4 DAC FIFO underflow (sticky) |
| `0x30` | `AUDIO_CTRL` — bit 0 input channel swap, bit 1 reference-channel sign invert, bit 2 error-channel sign invert (per connection-plan section 8's "software-controlled input-channel swap and sign inversion") |
| `0x34` | `OUTPUT_GAIN` — Q1.23 signed multiplier applied ahead of the limiter |
| `0x38` | `OUTPUT_CTRL` — bit 0 mute (registered, highest priority), bits `[15:8]` gain-ramp step-per-frame |
| `0x3c` | `LIMITER_THRESHOLD` — Q1.23 unsigned clamp level |
| `0x40` | `RECORD_ENABLE` — bit 0: arm DMA capture of the live `y`/`err` stream (see "Stream router changes") |
| `0x44` | `ADC_FRAME_COUNT` / `0x48` `DAC_FRAME_COUNT` — free-running, for the connection plan's "ADC and DAC frame counts" diagnostic |
| `0x4c` | `SATURATION_COUNT` — sticky-until-cleared limiter-clamp count |
| `0x50` | `CAPTURE_DROP_COUNT` — see above |
| `0x54` | `ADC_PEAK` / `0x58` `DAC_PEAK` — free-running peak-magnitude meters, clear-on-read or write-one-to-clear (pick one and document it, per the platform plan's "all status semantics must be documented as pulse, sticky, or live state" requirement) |

This is a real expansion of the register bank (roughly doubling its current
size) but stays inside the same 64 KiB AXI-Lite window and the same
`axi_control_regs`/UIO region Phase 3/4 already established — no new UIO
region or device-tree change is needed for registers. `AUDIO_ENABLE` being
separate from `MODE`/`REPLAY_ENABLE` is the one deliberate departure from
the Phase 4 register-naming pattern, and is load-bearing: bringing up the
clock domain must be a separate, independently-observable step from
selecting the live datapath, or the clock-only bring-up test in the
connection plan (section 12.2) has no register-level way to be performed
before any audio routing exists.

## Software

New tool `sw/phase5_live_test.c`, structurally different from
`phase3_replay_test.c`/`phase4_closed_loop_test.c` since there is no
input-vector file to replay and no bit-exact reference to compare against
(the acoustic path is not deterministic) — this is a control/monitoring
tool, not a vector-replay-and-compare tool:

```text
phase5_live_test clock-check          # AUDIO_ENABLE=1, poll AUDIO_STATUS.clk_locked, report
phase5_live_test dac-test --freq 1000 --gain -40dB   # bypass FxLMS, tone out, mute-first
phase5_live_test adc-test             # report ADC_PEAK per channel over a window
phase5_live_test bypass-monitor       # MODE=2, DAC muted, adaptation observed via debug/coeff dump
phase5_live_test record OUT.wav --seconds N           # RECORD_ENABLE=1, drain DMA S2MM to a WAV file
phase5_live_test live --gain-ramp-ms 2000              # full live ANC, staged gain ramp, watchdog armed
```

Every subcommand above corresponds directly to a step in the connection
plan's section 12 bring-up procedure — this tool is the software half of
that procedure, not a new test plan. `record` reuses the exact DMA/UIO
S2MM-draining code already proven in `phase3_replay_test.c`/
`phase4_closed_loop_test.c` (same chunked-transfer loop, same UIO buffer
mapping), just without a paired MM2S feed and without a bit-exact reference
comparison at the end — write frames straight to a WAV file instead.

A software watchdog (the connection plan's section 13 requirement) belongs
in this tool: `live` mode must write a periodic heartbeat register (or rely
on a hardware timeout counting `pl_clk` cycles since the last register
write, whichever proves simpler once `AUDIO_STATUS`'s exact semantics are
implemented) and the RTL must force `force_mute` if the heartbeat lapses —
process crash, `Ctrl-C`, or a hung DMA must not leave the amplifier driving
an unattended, unmuted output.

## Verification

There is no bit-exact reference for the acoustic path — this is the one
phase in this project where "verified" means something different from
Phase 3/4's 0-mismatch bar. Verification here is staged confidence-building,
directly following the connection plan's section 12 procedure, plus the RTL
layers this plan adds underneath it:

1. **RTL simulation**, before any hardware bring-up:
   - `audio_clk_gen.sv`: simulate the MMCM behaviorally (or a
     behavioral-frequency stand-in if MMCM simulation models are
     unavailable in the sim toolchain) and confirm MCLK/BCLK/LRCK ratios
     and `clk_locked` timing.
   - `i2s_rx.sv`/`i2s_tx.sv`: standalone testbenches driving/checking the
     exact bit-level framing from the connection plan section 7 (LRCK
     polarity, one-BCLK MSB delay, edge-of-change vs. edge-of-sample) —
     get this bit-exact against the spec before it ever touches silicon,
     the same isolate-first discipline used for `secondary_path_fir.sv`.
   - `audio_cdc_fifo.sv`: standalone, with `audio_clk`/`pl_clk` run at
     their real, non-integer-related rates (not the same clock, not a
     clean ratio) to actually exercise the async boundary, including
     both-full and both-empty corner cases.
   - `fxlms_live_stream.sv` + `audio_output_stage.sv`: a testbench feeding
     synthetic ADC frames (impulse, tone, silence, full-scale) through the
     complete chain (RX → CDC → core → gain/limiter/mute → CDC → TX) and
     checking framing, saturation, and mute-priority behavior — no MATLAB
     comparison is meaningful here (there is no acoustic-path model), so
     this checks the digital chain's own correctness, not agreement with
     an external reference.
2. **FPGA bring-up**, following `docs/zu15mini_fl1010_pmod_i2s2_connection_plan.md`
   section 12 exactly, steps 12.1 through 12.8, in that order, with the
   safety requirements in its section 13 observed throughout (every DAC
   test begins muted at digital zero; adaptation is enabled only after
   clocks/streams/path-estimate are all confirmed valid).
3. **Utilization check** (see "Core sharing" above) before finalizing
   whether Phase 5 gets its own `anc_fxlms_24k_bram` instance or shares one.

## Implementation order

1. Resolve the `pl_clk` real-time budget decision (see "Clocking, and a
   real-time budget problem this phase actually has to solve" above)
   **before writing any other Phase 5 RTL** — if raising `pl_clk` is the
   chosen path, reconfigure the PS0 IP and run a real implementation pass
   on the current (post-refactor) `rtl/` sources to get an actual timing
   report, since nothing else in this plan is worth building against a
   clock configuration that cannot sustain 24 kHz ANC in the first place.
2. Remove the stale `idx_reg`/`w_ctrl_reg` multicycle exception from
   `fpga_top.xdc` (independent cleanup, can be done alongside step 1's
   implementation run).
3. `audio_clk_gen.sv` (MMCM + dividers) — simulate ratios, then bring up
   on hardware in isolation (connection-plan section 12.2's clock-only
   test) before any other Phase 5 RTL exists. This is the highest-risk,
   foundational step, same role `err_valid`/`ANC_ERR_WAIT` played for
   Phase 4 — nothing downstream can be trusted until the clock domain is
   confirmed real.
4. `i2s_tx.sv`, verified standalone, then hardware DAC-only bring-up
   (section 12.3) — digital zero and mute first, then a low-amplitude
   tone, before any ADC or FxLMS involvement.
5. `i2s_rx.sv`, verified standalone, then hardware ADC-only bring-up
   (section 12.4).
6. `audio_cdc_fifo.sv`, verified standalone against non-integer-ratio
   clocks; then full-duplex direct loopback (ADC→DAC through the CDC
   FIFOs only, no FxLMS) on hardware (section 12.5) to confirm the CDC
   path end-to-end before the core is involved at all.
7. Resolve the core-sharing-vs-third-instance question (utilization check
   on the current Phase-4 bitstream first); build `fxlms_live_stream.sv`
   and `audio_output_stage.sv` accordingly; extend `axi_control_regs.sv`
   and `fpga_top.sv`'s router for `MODE=2`.
8. FxLMS bypass monitoring on hardware (section 12.6): route real ADC
   frames into the core's inputs, DAC still muted, adaptation off,
   confirm one atomic transaction per LRCK frame and the processing
   deadline holds at 24 kHz — this is also where step 1's `pl_clk`
   decision gets its real-world confirmation, since this is the first
   point real ADC frames are actually paced by LRCK against the core's
   true processing time.
9. `sw/phase5_live_test.c`, built incrementally alongside steps 3–8 above
   (`clock-check` as soon as step 3 lands, `dac-test`/`adc-test` alongside
   steps 4–5, etc.) rather than written all at once at the end — each
   subcommand is also that step's hardware bring-up test.
10. Secondary-path identification on hardware (section 12.7), then live
    ANC with full safety staging (section 12.8) — the actual Phase 5 exit
    criterion.
