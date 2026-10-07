# Live-mode shutdown timeout fix — 2026-10-05

## Reproduced defect

`live-record` leaves audio enabled during a three-second trailing raw-ADC
baseline, but changes CW_MODE to MODE_IDLE (arbiter mode 3) immediately after
the ANC interval. Software is not synchronized to the ~41.67 us sample period.
The old arbiter switched its entire request bundle immediately, including
`err_valid=0` for mode 3. If the core was in ANC_DOT, it subsequently entered
ANC_ERR_WAIT and could never leave it. The existing 4096-cycle processing
watchdog then latched live_faults bit 2 (`0x4`) and muted the output. Switching
after the error was accepted did not cause the timeout, explaining the race.
A switch at ANC_ERR could also substitute zero for the last error update.

The RTL regression reproduces the actual live-to-idle mode switch using the
full 750/1050-tap KR260 core, valid regular frame pulses, and the unmodified
fault monitor. The old design fails with `destination=3 faults=4 idle=0`.
This establishes a concrete RTL defect consistent with the lab failures;
the old board status does not identify which timeout branch fired or when.

## Change

Latch the accepting wrapper's mode while the core is idle. While busy,
retain that wrapper's operand/error-valid bundle until the transaction
completes. Once idle, select the currently requested mode for new work.
The same shared-arbiter correction is mirrored in root `rtl/`.
No fault bits, recording ABI, timeout thresholds, or arithmetic were changed.
Caller wrappers must continue holding transaction inputs until completion.
This fix preserves the active transaction; it is not a queue for start pulses
from a different wrapper while the core is busy.

## RTL validation

- Old RTL: deterministic live-to-idle switch reproduces fault 0x4.
- Fixed RTL: 28 stop-phase/mode cases, ANC and identification, pass with the
  final controller and SHAT arrays identical to an uninterrupted reference.
- Live SHAT persistence: 2000 controller outputs match the bit-exact oracle.
- Phase 5 units: genuine frame/processing timeouts, clock loss, FIFO faults,
  watchdog, mute and recovery checks still pass.

Xcelium is not installed/configured here (`~/xc2403.env` is absent).
Tests ran with Verilator 5.042. Reproduce with:

```bash
bash lab/results/2026-10-05_live_mode_drain_fix/run_rtl.sh
```

Both the new mode-drain test and previously unwired live-SHAT regression are
also added to the Xcelium `kr260_dma/fpga/sim/run_units.sh` suite.

## Build and board validation

Vivado 2024.2 synthesis, implementation, bitstream generation and XSA export
passed on 2026-10-05. Setup slack: 1.382 ns; hold slack: 0.010 ns.
The corrected bundle is `kr260_dma/fpga/app_axil_dma_drain/`, with matching
`kr260_dma/fpga/kr260_axil_dma_drain_top.xsa`. SHA-256 of the image:
`d8a4d7ed9f76cecffa1e1303a97af0e1acda950513ea54d779d5a1d175f2ca03`.
The source/image/XSA hashes were rechecked after the server restart.

**Deployed and hardware-validated on 192.168.1.138 on 2026-10-06.**
The board became reachable after the earlier interruption. The corrected
`kr260_axil_dma_drain` app is active; original REC2 remains available.

- Matching C tool compiled on aarch64; staged and installed hashes verified.
- Selftest, audio clock check and 513-frame recording passed.
- Phase4: 0/48000 Y mismatches and 0/48000 E mismatches; 14.17 dB digital
  attenuation, matching the MATLAB vectors.
- Twenty 7-second live captures (3 off / 1 on / 3 off) passed.
- One 30-second live capture (3 off / 24 on / 3 off), 720000 stereo frames,
  passed. Retrieved WAV lengths and frame markers were verified.
- All live captures: zero live faults, recording overflow and capture drops.

These tests used zero output gain and validate the shutdown/recording path,
not acoustic cancellation. Genuine frame/processing timeouts remain enabled.
Speaker output was muted/disabled by normal tool cleanup. No boot-default
change was made. See `deployment.json` and `hardware_validation.json`.

Reproduction steps (Paramiko interpreter with the lab
credentials as described in RUNBOOK.md):

```bash
/tmp/fxlms-deploy-venv/bin/python lab/results/2026-10-05_live_mode_drain_fix/load_board.py
/tmp/fxlms-deploy-venv/bin/python lab/results/2026-10-05_live_mode_drain_fix/validate_board.py
```

Deployment uses a separate `kr260_axil_dma_drain` app and compiles the tool on
aarch64 under `~/kr260_axil_dma/drain_test/`. Validation runs bit-exact Phase4,
20 short start/stop live captures and one 30-second live capture, with zero
speaker output gain. This validates transport/shutdown, not acoustic attenuation.
Discover UIO nodes dynamically. No boot-default change is included.
