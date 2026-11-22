# NLMS regression logs (2026-11-21)

`../run_regressions.sh` → `ALL_REGRESSIONS_PASS` (about 42 s):

| Log | Result |
|---|---|
| `phase4_legacy_param.log` | 48000/48000 y and e exact, arbiter NLMS_ENABLE=0 |
| `phase4_nlms_enabled.log` | 48000/48000 y and e exact, arbiter NLMS_ENABLE=1 (Phase4 ignores mu) |
| `phase4_head_rtl_baseline.log` | Same bench on the committed (HEAD) RTL: 48000/48000 exact |
| `live_mode_drain.log` | all DRAIN_CASE_PASS |
| `live_shat_persistence.log` | 2000 samples exact |
| `shared_anc_top_objective0.log` | SHARED_ANC_TOP_PASS (legacy FXE3 top, new ports unconnected) |
| `anc3_reference.log`, `anc3_modes.log` | ANC3 focused regression pass |

## Phase4 bench copy

The tracked `kr260_dma/fpga/tb/tb_phase4_integration.sv` hangs on the committed
RTL as well. The first run here stalled for 2 h at result_count 0 with the core idle,
and HEAD RTL reproduces it. That bench holds `mode=1` from t=0, so the Phase4 stream
raises its single `start_anc` while the core is still in its reset CLR_ALL. Since the
2026-10-05 drain fix (2dc3f7e), the arbiter's `transaction_mode` resets to 3 and owns
the core during that clear, so the request is dropped and the bench waits forever.
The board selects mode 1 only after reset, so board Phase4 is unaffected.

`tb_phase4_integration_modeafterreset.sv` is a copy that holds mode 3 through reset
and the shat/plant loads, then selects mode 1, the same order the board uses. The tracked
bench is unchanged. Its last pass in `sim/results/phase4_integration_fixed.log`
predates 2dc3f7e. Each xrun in the script now has a 900 s timeout.
