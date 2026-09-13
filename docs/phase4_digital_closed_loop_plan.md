# Phase 4: Digital Closed-Loop ANC — Design Plan

## Status

Implemented and verified. This document retains the design rationale, while
the following as-built summary is the current interface and behavior.

### As-built Phase 4 behavior

- `rtl/fxlms_closed_loop_stream.sv` accepts one 64-bit AXI-stream frame with
  `x[n]` in bits `[23:0]` and `d[n]` in bits `[47:24]`; it returns `y[n]` in
  `[23:0]` and `e[n]` in `[47:24]`, with `TLAST` and `TKEEP` preserved.
- `rtl/secondary_path_fir.sv` computes the registered 750-tap digital plant
  and waits through the core's `ANC_ERR_WAIT` handshake before producing
  `e[n] = sat24(d[n] - sat24(S_test*y_history))`.
- Phase 3 replay, Phase 4 closed loop, and Phase 5 live processing share one
  `anc_fxlms_24k_bram` through `rtl/fxlms_core_arbiter.sv`; the selected path
  is controlled by `MODE=0`, `1`, or `2` respectively. `MODE=3` keeps the
  FxLMS core idle for WAV playback or direct I2S loopback.
- Coefficients are loaded through `DPLANT_COEF_ADDR` (`0x1c`) and
  `DPLANT_COEF_DATA` (`0x20`); `MODE` is at `0x24`. The existing `shat`
  window remains at `0x14/0x18`.
- `sw/phase4_closed_loop_test.c` loads both coefficient sets, pulses
  `DMA_RESET`, streams `x/d` through AXI DMA, and compares captured `y/e`
  against the MATLAB vectors. No new UIO region is required.
- The current reset defaults are `MODE=3` and `REPLAY_ENABLE=1`; software
  must select `MODE=1` and reload coefficients before a Phase 4 run.

The Phase 4 Xcelium regression passes with zero MATLAB mismatches through the
shared-core arbiter. FPGA timing closure and board DMA execution remain
separate hardware gates.

## Objective

Implement Phase 4 from `docs/fpga_fxlms_verification_platform_plan.md`
(sections 4.2 and 13): close the secondary-path loop in hardware instead of
open-loop replay. Software supplies a reference `x[n]` and a primary
disturbance `d[n]`; a programmable digital-plant FIR in the PL models the
true secondary path `S(z)` against the FxLMS core's *own* `y[n]`:

```text
ysec[n] = S_test(z) * y[n]
e[n]    = d[n] - ysec[n]
```

`e[n]` feeds back into the FxLMS core's own coefficient update — unlike
Phase 3, which replays a precomputed `e[n]` and never closes the loop around
real hardware output. This is the principal system-level correctness test
before live I2S (Phase 5): it exercises real adaptive behavior under a known
secondary path, with no codec/acoustic uncertainty.

## Why this is not just "Phase 3 plus a FIR"

The obvious-looking approach — bolt a secondary-path FIR onto the DMA
capture path the way `fxlms_replay_stream` bolts onto `anc_fxlms_24k_bram`
today — does not work, because of a timing fact discovered while building
Phase 3 and the two-shared-MAC refactor (see
`docs/two_shared_macs_fxlms_plan.md`, "As-built notes"):

`anc_fxlms_24k_bram`'s `ANC_DOT` state produces `y_out`/`y_valid` and
transitions straight to `ANC_ERR`, which reads `err_in` **on the very next
clock edge**. In Phase 3 this is fine — `fxlms_replay_stream` latches
`err_in` from the DMA input frame long before `ANC_DOT` even starts, so it
is already stable. But a *real* secondary-path FIR cannot produce
`ysec[n] = dot(s_test, y_hist)` (750 taps, `y_hist` including the sample
`y[n]` that just became valid) within that single cycle — a 750-tap dot
product pipelined through two shared MAC lanes (the same pattern
`anc_fxlms_24k_bram` itself now uses) takes on the order of 750+ cycles, not
1.

**Conclusion: `anc_fxlms_24k_bram` itself must change.** It needs a way to
*wait* for `err_in` to become valid instead of assuming it already is. This
is the central design decision of this plan; everything else follows from
it.

## Core RTL change: an `err_valid` handshake

Add one input port, `err_valid`, and one new state, `ANC_ERR_WAIT`, inserted
between `ANC_DOT`'s terminal cycle and the existing `ANC_ERR`:

```text
ANC_DOT (last cycle: y_out/y_valid fire) -> ANC_ERR_WAIT -> ANC_ERR -> ANC_UPDATE
```

`ANC_ERR_WAIT` simply holds (`if (err_valid) st <= ANC_ERR; else stay`) —
the core is otherwise idle here, no MACs in flight, so this costs nothing
resource-wise, only cycles. `ANC_ERR` behaves exactly as it does today
(latch `e_reg <= err_in`), so `ANC_UPDATE` is untouched.

**Backward compatibility with Phase 3 is automatic, not incidental**: tie
`err_valid = 1'b1` permanently and the core's behavior is bit-for-bit
identical to today (`ANC_ERR_WAIT` is entered and immediately left the same
cycle). `fxlms_replay_stream.sv` needs exactly one new line — tying its new
`err_valid` port high — and nothing else about it changes. This should be
verified explicitly (re-run the existing Phase 3 regressions unmodified
against the changed core) before building anything new on top of it.

`idle` (the port added for Phase 3) continues to mean exactly what it means
today — `st == IDLE` — so `fxlms_replay_stream`'s existing
`core_idle`-gated `sample_tick` logic needs no change either.

## New module: `secondary_path_fir.sv`

A programmable, loadable-coefficient FIR computing `ysec[n]`, structured
like a smaller sibling of `anc_fxlms_24k_bram` rather than a new design:

- **Taps**: parameterized `S_LEN` (750 to match `s_true`/`shat` by default,
  matching the MATLAB reference and `PATH_LEN`).
- **Datapath**: reuse the exact two-shared-MAC pipelined-dot-product pattern
  from `anc_fxlms_24k_bram`'s `ID_DOT`/`ANC_DOT` (registered operands,
  1-cycle-latency registered product, fill/drain over `idx = 0..S_LEN`) —
  not a literal 750-deep shift register. One MAC lane is enough here (only
  one dot product, no parallel second term the way `ANC_DOT` has
  y-term/xf-term), so this is a *smaller* resource footprint than the ANC
  core's own dot product, not a second copy of it.
- **`y` history**: its own circular buffer (`y_hist[0:S_LEN-1]`,
  `mod_addr`-style addressing, same idiom as `u_hist`/`x_hist`), *not*
  shared with the ANC core's `x_hist` — it stores the core's `y[n]`
  sequence, a different signal entirely. Written once per accepted sample.
- **Coefficients**: `s_coef[0:S_LEN-1]`, loaded via the same
  address-counter-plus-data-commit pattern as `axi_control_regs`'s existing
  `COEF_ADDR`/`COEF_DATA` window (see below) — auto-increment on write,
  explicit reset via an address write of 0.
- **Interface**: `y_in`/`y_valid_in` (from the core), `d_in` (latched
  alongside `x_in` when the sample is accepted, same latching discipline
  Phase 3 already established for `err_in`), `e_out`/`e_valid_out`
  (`e_out = sat24(d_in - sat24(ysec))`, matching the saturation the
  MATLAB/testbench closed-loop model already applies at each step), plus the
  coefficient-load port pair.

This keeps the FIR fully decoupled and independently testable in isolation
(a standalone testbench feeding known `y[n]`/`d[n]`/`s_test` sequences and
checking `e[n]`, before it's ever wired to the real core) — the same
isolate-then-integrate approach that made Phase 3's debugging tractable.

## New wrapper: `fxlms_closed_loop_stream.sv`

Parallel to `fxlms_replay_stream.sv`, not a modification of it (see
"Coexistence" below for why). One input AXI-stream beat carries `x[n]` in
`[23:0]` and `d[n]` in `[47:24]` (matching the input frame layout in
`docs/fpga_fxlms_verification_platform_plan.md` section 6's "Digital
closed-loop input" row); one output beat carries `y[n]` in `[23:0]` and
`e[n]` in `[47:24]` ("Result output" row, same as Phase 3's output layout,
so capture software needs no change there).

Sequencing per sample:

1. Accept `x[n]`/`d[n]` when `core_idle` (same gating Phase 3 uses).
2. Assert `sample_tick` to the core with `err_valid` low (via the FIR's
   `e_valid_out`, wired straight through — no separate mux/state machine
   needed in the wrapper itself for this part).
3. When `core.y_valid` fires, latch `y[n]` into the FIR's `y_in` and pulse
   its `y_valid_in`.
4. The FIR runs its own multi-cycle dot product; when `e_valid_out` fires,
   the core (sitting in `ANC_ERR_WAIT`) proceeds on its own — the wrapper
   does not need to sequence this explicitly, `err_valid` is just wired from
   the FIR's `e_valid_out` to the core's `err_valid` input.
5. When the core reaches `idle` again, emit the output beat (`y[n]` from
   step 3, `e[n]` from the FIR) and accept the next input sample.

This wrapper is deliberately *thinner* than it looks — most of the
sequencing complexity lives inside the core (`ANC_ERR_WAIT`) and the FIR
(its own dot-product FSM), not in new wrapper-level state. That is
intentional: it is the same lesson from Phase 3's `sample_tick`-drop
deadlock — cross-module timing dependencies belong in an explicit
handshake signal (`err_valid`/`e_valid_out`), not in a wrapper's implicit
assumption about how many cycles something else takes.

## Control registers

Extend `axi_control_regs.sv` (offsets `0x1C` and up are free today) rather
than opening a new AXI-Lite window:

| Offset | Register |
|---|---|
| `0x1c` | `DPLANT_COEF_ADDR` — write: set the FIR's coefficient-address counter; read: current value (mirrors `COEF_ADDR` exactly) |
| `0x20` | `DPLANT_COEF_DATA` — write: commit `s_coef[DPLANT_COEF_ADDR] = data[23:0]`, then auto-increment (mirrors `COEF_DATA` exactly) |
| `0x24` | `MODE` — bit 0: `0` = Phase 3 replay path, `1` = Phase 4 closed-loop path (see "Coexistence") |

Naming follows `docs/fpga_fxlms_verification_platform_plan.md` section 9's
already-reserved "Digital-plant control" (`0x060`) and "Digital-plant
coefficient window" (`0x4000`) entries in spirit — call the secondary-path
FIR the "digital plant" throughout, matching that doc's own terminology,
even though the concrete offsets differ (that table describes a much larger
eventual register map with big per-purpose windows; folding two more
registers into the existing compact bank is the right amount of new surface
for this phase specifically).

## `fpga_top.sv`: a real stream router, not a bigger wrapper

`docs/fpga_fxlms_verification_platform_plan.md` section 3 already specifies
an "Audio stream router" selecting among replay, closed-loop, and (later)
live I2S, all sharing one capture path — Phase 4 is the first phase that
actually needs it. Concretely: instantiate `fxlms_closed_loop_stream`
alongside the existing `fxlms_replay_stream`, **each with its own
`anc_fxlms_24k_bram` instance** (a core mid-sample can't serve two
wrappers), and add a 2:1 mux on the DMA-facing AXI-stream signals, selected
by the new `MODE` register, replacing the direct `fxlms_replay_stream`
connection in `fpga_top.sv` today.

### Coexistence vs. replacement, and its resource cost (historical)

Running two core instances (Phase 3's and Phase 4's) simultaneously in one
bitstream roughly doubles the ANC-core resource footprint (BRAM for the five
750/1050-entry memories, plus the two-shared-MAC datapath) that the
two-shared-MAC refactor just worked to shrink — on top of the FIR's own
smaller footprint. The alternative — Phase 4 replaces Phase 3's wrapper
entirely, one core, one mode, no mux — is cheaper and simpler, at the cost
of needing to swap `MODE`/rebuild to get back to Phase 3's exact regression
path.

The implemented design chose the shared-core alternative. The three wrappers
are mutually exclusive under `MODE`, so one core is sufficient; the Phase 4
digital-plant FIR remains local to `fxlms_closed_loop_stream`.

## Timing / cycle budget

Per-sample cost, 100 MHz PL clock, 24 kHz budget = 4167 cycles:

- ANC core (unchanged from the two-shared-MAC refactor): ~2627 cycles
  (`ANC_DOT` ~1051, `ANC_ERR_WAIT`+`ANC_ERR`+`ANC_UPDATE` ~1576), *plus*
  however long `ANC_ERR_WAIT` actually stalls.
- Digital-plant FIR: one-lane pipelined 750-tap dot product, same shape as
  `ID_DOT` — ~751 cycles fill-to-drain, plus a handful of cycles for
  latching `y_in` and computing/saturating `e_out` from `d_in`.

Total ≈ 2627 + ~755 ≈ 3382 cycles — comfortably under 4167 (~19% margin),
without needing to overlap the FIR's computation with anything else. If
future margin gets tight, the FIR could start as soon as `y_valid` fires
(cycle ~1051) fully in parallel with... nothing else is happening in
`ANC_ERR_WAIT` anyway, so this "overlap" is already free; no additional
optimization is needed for Phase 4 to fit.

## Software

A new userspace tool, `sw/phase4_closed_loop_test.c`, following
`sw/phase3_replay_test.c`'s structure closely: load `s_test` coefficients
through the new `DPLANT_COEF_ADDR`/`DPLANT_COEF_DATA` window (same loop
shape as the existing `shat` load), set `MODE=1`, stream `x[n]`/`d[n]`
through chunked DMA (same chunking/pacing code, different frame layout),
capture `y[n]`/`e[n]`, and pulse `DMA_RESET` first (the existing fix from
`e713743` applies identically here — a second run without a reboot needs
the same reset).

## Verification plan and current evidence

The implemented Xcelium suite exercises the standalone FIR, Phase 3/4
shared-core compatibility, AXI-stream packet boundaries and stalls, and the
integrated Phase 4 path. The full synthetic suite reports zero `y/e` integer
mismatches against the MATLAB vectors. The remaining checks are Vivado timing,
vendor AXI-DMA/VIP behavior, and board execution; simulation does not claim
those gates.

The MATLAB reference for this is not new: `tb_anc_fxlms_24k_merged.sv`'s
ANC-phase loop *already computes exactly this closed loop* today, entirely
in testbench code (`s_true`, `d_vec`, a `y_hist` shift register, computing
`err_in` from the RTL core's own `y_out` each sample) — it is the software
model of precisely what Phase 4 needs to build in hardware. That means:

1. **No new MATLAB run needed.** The existing
   `matlab/matlab_out_bittrue_fixed_v2_24k/{x,d,s_true,y,e}_q23_int.txt`
   vectors are the Phase 4 golden reference, the same way `x`/`e`/`y` were
   reused for Phase 3's open-loop replay.
2. Standalone `secondary_path_fir.sv` testbench first: feed it `y_q23_int.txt`
   (as if it were the core's own output) and `s_true_q23_int.txt`, check its
   `e_out` stream against `e_q23_int.txt` directly — isolates FIR
   correctness before the core is even in the loop, mirroring how
   `fxlms_replay_stream` was verified standalone in Phase 3.
3. Core regression with `err_valid` tied high: re-run the existing
   `sim/run_x` and the standalone `fxlms_replay_stream` check unmodified —
   must still show 0 mismatches, proving the new state didn't disturb
   Phase 3 behavior.
4. Full closed-loop regression: a new testbench instantiating
   `fxlms_closed_loop_stream` (core + FIR together) fed `x_q23_int.txt`/
   `d_q23_int.txt`, compared bit-exactly against `y_q23_int.txt`/
   `e_q23_int.txt` — this is the real Phase 4 acceptance test, and should
   reproduce `tb_anc_fxlms_24k_merged.sv`'s own 0-mismatch result exactly,
   since it's computing the identical closed loop in real hardware timing
   instead of testbench code.
5. Vivado MPSoC VIP smoke test (mirroring
   `fpga/audio_dma/tb/tb_fpga_phase3_replay_check.sv`): coefficient load for
   *both* windows, `MODE=1`, a short DMA-driven run, checked against a
   truncated prefix of the same vectors — the sandbox-level hardware-path
   check, same role it played for Phase 3.

## Implementation order

1. Add `err_valid`/`ANC_ERR_WAIT` to `anc_fxlms_24k_bram.sv`; tie it high in
   `fxlms_replay_stream.sv`; re-verify Phase 3 regressions unchanged before
   writing anything else. This is the highest-risk, foundational step —
   everything downstream assumes it is correct and does not regress Phase 3.
2. `secondary_path_fir.sv`, verified standalone against
   `s_true`/`y`/`e` vectors.
3. `fxlms_closed_loop_stream.sv`, wiring the (now-modified) core to the FIR.
4. `axi_control_regs.sv` register additions; `fpga_top.sv` router/mux
   (resolve the coexistence-vs-replacement question from above first, since
   it changes the shape of this step).
5. `sw/phase4_closed_loop_test.c` and device-tree updates if any new UIO
   region is needed (none should be, since Phase 4 reuses the existing
   control-register and DMA UIO regions).
6. Full verification per the plan above, in the order listed (standalone
   FIR, unchanged-core regression, full closed-loop regression, VIP smoke
   test) — each step is a cheap, fast gate before the next, the same
   discipline that made Phase 3 and the MAC-sharing refactor tractable to
   debug.
