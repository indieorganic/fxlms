# FxLMS Two-Shared-MAC Optimization Plan

> **Status: implemented.** `rtl/anc_fxlms_24k_bram.sv` was refactored per
> this plan (commit `b438726`, "refactor: share two registered Q23 MAC
> lanes across the FxLMS core"). The pre-refactor core is archived at
> `rtl/unused/anc_fxlms_24k_bram_single_mac.sv`. See "As-built notes"
> below for what was actually implemented, where it deviates from this
> plan, and the verification results. The original plan text below is
> kept as-is for historical context.

## Objective

Refactor `rtl/anc_fxlms_24k_bram.sv` so the ID and ANC phases share two
registered signed Q23 multiply-accumulate datapaths. The optimization must
reduce DSP usage while preserving bit-true behavior and the existing Phase 3
stream/control interface.

## Current implementation

The FSM contains separate ID and ANC states. `ANC_DOT` evaluates two filter
products per cycle, while `ANC_ERR`/`ANC_UPDATE` contain nested products for
coefficient adaptation. These expressions infer multiple combinational
multipliers and create the critical `idx_reg` to `w_ctrl_reg` path.

## Proposed microarchitecture

Instantiate two identical MAC lanes:

- signed `DW x DW` multiplier;
- Q23 scaling and 64-bit saturating accumulator;
- registered operands/result;
- selectable accumulator clear and enable;
- writeback select for `acc`, `acc_y`, `acc_xf`, `pwr_acc`, and update terms.

A small mode-controlled micro-sequencer selects operands and destinations:

1. `ID_DOT`: MAC0 computes `shat * u_hist`; MAC1 is idle or assists power.
2. `ID_PWR`: MAC0 computes `u_hist * u_hist`; MAC1 remains available.
3. `ID_UPDATE`: MAC0 computes `eid * u_hist`; MAC1 computes the gain/update
   product or performs the following coefficient update cycle.
4. `ANC_DOT`: MAC0 computes the control-filter term and MAC1 computes the
   filtered-reference term.
5. `ANC_UPDATE`: MAC0 and MAC1 update adjacent coefficients in alternating
   cycles, avoiding nested combinational multipliers.

The divider remains a separate multi-cycle block. Memory addressing and state
progression must guarantee that each MAC result is registered before it is
consumed by an accumulator or coefficient writeback.

## Scheduling and interface requirements

- Keep `start_id`, `start_anc`, `sample_tick`, `id_done`, `anc_active`,
  `y_valid`, and `y_out` semantics unchanged.
- Preserve circular-buffer ordering for `u_hist`, `x_hist`, and `xf_hist`.
- Preserve coefficient update order and signed Q23 rounding/saturation.
- It is acceptable for ID/ANC latency to increase, provided 24 kHz operation
  is sustained at the PL clock frequency.
- Do not change the external AXI, DMA, replay, or register interfaces.
- Keep the implementation outside the Vivado block design and simulatable with
  standalone SystemVerilog.

## Verification plan

1. Run the existing `sim/run_x` regression before and after the refactor.
2. Add assertions for MAC valid/ready timing, accumulator bounds, and state
   exclusivity.
3. Compare `y_out`, `xf_hist`, and coefficient memories against the current
   core for deterministic vectors, including zero, full-scale, negative, and
   impulse inputs.
4. Re-run the Phase 3 Vivado VIP testbench and DMA replay capture.
5. Confirm no sample loss at 24 kHz and verify reset/load-shat behavior.

## Implementation and acceptance criteria

- Synthesis reports fewer DSP blocks than the current core, with no unintended
  multiplier replication.
- Routed timing has non-negative setup and hold slack at the selected PL clock.
- Bit-true output tolerance is zero for deterministic integer vectors, or any
  deliberate cycle/rounding change is documented and reflected in the golden
  model.
- Existing Phase 2 and Phase 3 software flows remain compatible.
- Update `rtl/unused/README.md` only if an obsolete implementation is moved.

## Handoff notes for Claude Code

Start by making a cycle-accurate state/operation table from the current core;
do not modify the interface first. Implement the MAC lanes and sequencer in a
feature branch or easily revertible commit. Preserve the original core until
standalone simulation and Vivado VIP comparison pass. Record latency, DSP,
LUT, Fmax, and timing-summary deltas in the final review document.

## As-built notes

### Microarchitecture actually implemented

Two shared lanes, `mac0`/`mac1`, each a plain registered multiply with no
shift or saturation baked in (`mac{0,1}_raw <= mac{0,1}_a * mac{0,1}_b;`,
one unconditional pair of statements at the end of the main `always_ff`,
after the state `case`). `mac{0,1}_a/b` are combinational, blocking-assigned
inside whichever FSM state uses them that cycle (the same style already
used for the existing `addr`/`addr_next` scratch variables), so a lane's
registered product reflects whatever operands were loaded *last* cycle --
one cycle of latency from load to result, with no saturation or shift
applied inside the lane itself. Each call site applies exactly the
shift/saturation its original inline code applied, now reading a registered
product instead of a live one:

- **`ID_DOT`, `ID_PWR`** (independent, non-nested per-tap multiply):
  1-wide, pipelined on `mac0` only -- load tap `idx`'s operands while
  `idx < PATH_LEN`, accumulate tap `idx-1`'s registered result while
  `idx >= 1`, in the same cycle. `idx` runs `0..PATH_LEN` (one fill cycle,
  one drain cycle) instead of `0..PATH_LEN-1`.
- **`ANC_DOT`** (two independent per-tap multiplies, y-term and xf-term):
  same pipelined-loop shape, but `mac0` = y-term (`w_ctrl*x_hist`) and
  `mac1` = xf-term (`shat*x_hist`) for the *same* tap `idx` in parallel
  (xf-term only loaded while `idx < PATH_LEN`). One tap per cycle instead
  of two; `idx` runs `0..CTRL_LEN`.
- **`ID_UPDATE`, `ANC_UPDATE`** (nested multiply -- second multiply
  depends on the first's result): a `upd_stage` sub-sequencer (0/1/2)
  shared by both states (mutually exclusive) breaks the nest into two
  registered stages instead of one combinational chain. `ANC_UPDATE` is
  2-wide (processes taps `idx`/`idx+1` together on `mac0`/`mac1`, matching
  the original's pairing) and non-overlapped across pairs: stage 0 loads
  `err*xf` for both taps, stage 1 loads `MU_ANC*stage0` for both taps
  (reusing the same lanes), stage 2 writes both `w_ctrl` entries -- 3
  cycles per pair. `ID_UPDATE` is 1-wide (the original was already 1-wide
  here) using the same 3-stage shape -- 3 cycles per tap.
- **`ANC_ERR` was kept**, not folded into `ANC_UPDATE` as originally
  sketched: it latches `e_reg <= err_in` exactly one cycle after
  `y_valid`, matching the original's `ANC_DOT` -> `ANC_ERR` transition
  timing exactly. This was not cosmetic -- the bit-exact regression
  testbench (`tb_anc_fxlms_24k_merged.sv`) computes its closed-loop
  `err_in` in response to *observing* `y_valid`, so it is only guaranteed
  valid starting the cycle after `y_valid` fires. An earlier attempt that
  latched `e_reg` in the same cycle as `y_valid` (to fold `ANC_ERR` away)
  captured a stale `err_in` and broke `w_ctrl` adaptation entirely under
  that testbench; the real streaming wrapper (`fxlms_replay_stream`, which
  holds `err_in` stable for the whole sample regardless) would not have
  caught this. `ANC_UPDATE` now runs uniformly for every tap
  `0..CTRL_LEN-1` using `e_reg` (the original special-cased taps 0/1 in
  `ANC_ERR` using live `err_in`; since that live value and `e_reg` are
  identical by the time any tap in `ANC_UPDATE` runs, this is bit-identical,
  just simpler).
- The divider (`nlms_gain_div_q23`) is untouched, as planned.

### Deviation from the plan: a third, wide multiplier

`ID_UPDATE`'s second multiply (`norm_gain_q23 * prod_q23` in the original)
is **not** a `DW x DW` sample product -- both operands are the 64-bit
intermediates the original code used, and `norm_gain_q23` in particular can
legitimately exceed 24-bit range (a near-zero accumulated identification
power drives the normalized gain very large). Forcing this through a 24-bit
shared lane would silently truncate it and break bit-exactness; widening
*both* shared lanes to 64 bits just for this one case would give away most
of the DSP savings the refactor is for. It is kept as one dedicated,
unshared wide multiplier (`gain_mul_a/b/raw`, same registered-product
pattern as the two shared lanes) instead. Three registered multipliers
total, not two -- but two of them are narrow and shared across every other
state, and the wide one is used only in `ID_UPDATE`.

### Verification performed

Simulation-only, per the scope agreed for this pass (no synthesis/DSP/timing
report):

1. A standalone Xcelium testbench instantiating `fxlms_replay_stream`
   directly (bypassing DMA/SmartConnect/VIP entirely) reproduced MATLAB's
   `y[n]` bit-exactly for 20 samples of open-loop ANC replay.
2. The full `sim/run_x` regression (`tb_anc_fxlms_24k_merged.sv`, the full
   48000-sample MATLAB vectors): **0 mismatches** for both `y` and `e`
   (`Y_COMPARE`/`E_COMPARE` in `sim/rtl_dump/tb_status.log`).
3. `ANC_CYCLES` in that same log: 2627 cycles/sample average (`y` ready at
   1051, full sample done at 2627) against the ~4167-cycle budget for
   24 kHz at 100 MHz -- comfortable margin, confirming real-time operation
   is preserved despite the latency increase.
4. The RTL-learned identification `shat` (which no existing regression
   actually checks -- `tb_anc_fxlms_24k_merged.sv` always overwrites it
   with MATLAB's `shat_final` before running ANC) was compared against
   `shat_final_q23_int.txt` directly. It does **not** match exactly
   (724/750 taps differ, max abs error 37 out of ~1.5M-magnitude values).
   Re-running the identical check against the archived pre-refactor core
   (`rtl/unused/anc_fxlms_24k_bram_single_mac.sv`) produced the *exact
   same* mismatch pattern, value-for-value -- proving this is a
   pre-existing characteristic of the original design (not introduced by
   this refactor) and that the new core is a true bit-exact equivalent of
   the old one. Root-causing that pre-existing MATLAB divergence is out of
   scope for this plan.

Not done in this pass: MAC valid/ready/state-exclusivity assertions, the
zero/full-scale/negative/impulse vector sweep, the Vivado Phase 3 VIP
DMA-replay re-run, and the synthesis DSP/LUT/Fmax/timing report -- all
reasonable follow-ups if deeper confidence or real utilization numbers are
wanted later.

### Acceptance criteria status

| Criterion | Status |
|---|---|
| Fewer DSP blocks, no unintended replication | Not measured (no synthesis run this pass) -- structurally, 3 multiplier expressions total (2 narrow + 1 wide) replace what was many per-state inline multiplies |
| Non-negative timing slack at the target clock | Not measured (no synthesis run this pass) |
| Zero bit-true tolerance on deterministic vectors | **Met** -- 0 mismatches on the full 48000-sample regression |
| Phase 2/3 software flows remain compatible | **Met** -- port list, module name, and every other RTL file are unchanged |
| `rtl/unused/README.md` updated since an implementation moved | **Met** -- pre-refactor core archived and documented there |
