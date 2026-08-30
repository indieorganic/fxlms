# FxLMS Two-Shared-MAC Optimization Plan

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
