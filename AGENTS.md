# AGENTS.md

Orientation for an agent picking up this repo cold. This project has two
layers, built in this order:

1. **Core FxLMS IP** (repo root: `rtl/`, `tb/`, `sim/`, `matlab/`) -- a
   fixed-point (Q1.23) FxLMS active-noise-cancellation algorithm core,
   developed and verified in MATLAB then ported to SystemVerilog through
   "Phases 1-5" (digital platform -> DMA transport -> deterministic
   replay -> digital closed loop -> full-duplex live I2S). Background:
   `docs/fxlms_development_flow.md`.
2. **KR260 board port** (`kr260_dma/`) -- puts that core (plus a separate
   WAV record/playback path) on a real Kria KR260 FPGA board with real
   I2S audio hardware. **This is where almost all current work happens.**
   Full history/rationale: `docs/kr260_axil_live_anc_port.md` (long,
   numbered sections -- read the latest few sections first, they're
   appended chronologically and record the most recent bugs/fixes).

## Current state (as of 2026-09)

Three KR260 FPGA designs exist under `kr260_dma/fpga/`, in the order
they were built:

| Design | Bitstream dir | Tool | Status |
|---|---|---|---|
| `kr260_fxlms` | `app_fxlms/` | `kr260_fxlms_tool.c` | Superseded/historical -- an early live-ANC-only port with an open status-readback bug (`docs/kr260_fxlms_live_anc_port.md`). Not the current target. |
| `kr260_axil` | `app_axil/` | `kr260_axil_tool.c` | Standalone live ANC + Phase4 regression (no DMA). Still valid and deployed. |
| `kr260_audio` | `app_audio/` | `kr260_audio_tool.c` | Standalone WAV record/playback via `axi_dma`. Still valid and deployed. |
| **`kr260_axil_dma`** | `app_axil_dma/` | `kr260_anc_tool.c` | **Current/latest**: merges `kr260_axil` + `kr260_audio` into one bitstream, mode-switched via the `CW_MODE` register (`MODE=2` live ANC/loopback default, `MODE=1` Phase4, `MODE=4` WAV). One shared Pmod I2S2 front end. Design writeup: `docs/kr260_axil_live_anc_port.md` §11; architecture/build flow: `docs/kr260_axil_dma_design_report.md`. |

`kr260_anc_tool.c` is a superset of `kr260_axil_tool.c` (same live/
loopback/identify/phase4 commands, same flags) plus `kr260_audio_tool.c`'s
WAV commands (`play`, `record`, `wav-loopback`). Prefer working on
`kr260_axil_dma`/`kr260_anc_tool.c` for anything new; the standalone tools
still get bugfixes mirrored into them when the bug is shared (see below).
The combined design also has `live-record`: it captures both raw ADC
channels into DDR while live ANC runs, with ANC-on frame markers and a
30-second total capture limit. Lab procedure:
`lab/guides/ONE_BOARD_LIVE_CAPTURE_TEST_PLAN.md`.

## Hardware

Two boards, both `ubuntu`/`kria8964` (password in plaintext by repo
owner's choice -- see `lab/guides/RUNBOOK.md` §2 for the caveat):

- `192.168.1.132`
- `192.168.2.224`

They live on different lab subnets and have **not both been reachable at
the same time** historically -- ping both before assuming a board is
down. Both currently have `kr260_axil` and `kr260_axil_dma` deployed and
regression-verified (full pass: `selftest`, bit-exact `phase4` at
14.17 dB attenuation, bit-exact live `loopback`, `play`/`record`/
`wav-loopback`). SSH via `paramiko` with password auth, not plain `ssh`
(see RUNBOOK.md §2 for the exact snippet and the `sudo -S -p ''` piping
pattern needed for non-interactive root commands -- there's no TTY, so
plain `sudo` in a script hangs or fails).

**Board tools must be built on-device (aarch64)**, not cross-compiled
from an x86 dev machine -- `gcc -O2 -Wall -Wextra -o <tool> <tool>.c -lm
[-lpthread for kr260_anc_tool]`, run over the same SSH session.

Full operator references:
- `lab/guides/RUNBOOK.md` -- remote/headless operation, all boards,
  all designs, troubleshooting (§8 has known gotchas: bus-wedge risk on
  bad register writes, `~` expansion breaking under elevated `sudo -S
  bash -c`, the DMA-hang board-state issue).
- `lab/guides/LAB_GUIDE.md` -- physical setup (mic/speaker wiring,
  channel convention), identification, live testing, data capture, and
  the host-injected reference/error calibration procedure.
- `lab/scripts/board_scripts/README.md` -- the `~/kr260_axil_dma/`
  on-board bundle layout and the convenience scripts (`load_app.sh`,
  `quickcheck.sh`, `run_regression.sh`, `anc_*.sh`, `cal_*.sh`). These
  scripts' own internal `sudo` calls need a real TTY or passwordless
  sudo -- in an unattended/SSH-piped session, run their commands
  individually with `sudo -S` piping instead (RUNBOOK.md §8).

## Simulation (Cadence Xcelium, `xrun`)

Two separate suites, don't confuse them:

- **Core IP** (root `sim/`): `cd sim && ./run_x` is the main regression;
  `run_phase5_units.sh`/`run_phase5_synthetic.sh` run specific Phase 5
  testbenches. Needs `source $HOME/xc2403.env -64bit` first if not
  already in your environment.
- **KR260 board port** (`kr260_dma/fpga/sim/`): `run_units.sh` runs the
  audio-DMA-side unit tests (i2s playback/record streams, DAC CDC
  upsample, ctrl regs) against `kr260_dma/fpga/rtl/`+`tb/`. Invocation
  pattern for one-off/new testbenches (this is what actually works, confirmed
  during the live-shat-persistence investigation): source the env and
  run `xrun` in the *same* Bash call (env vars from `source` don't
  persist across separate tool invocations), from
  `kr260_dma/fpga/sim/results/` as the working directory:
  ```bash
  source $HOME/xc2403.env -64bit && xrun -64bit -sv -top <tb_name> \
    <file list> +vectors=<path> -l <log>
  ```

**Known gap**: `kr260_dma/fpga/tb/tb_live_shat_persistence.sv` (a
permanent bit-exact regression test for the shat-persistence bug, see
below) is verified passing but **not yet wired into `run_units.sh`** --
run it manually with the pattern above if you touch anything near
`fxlms_core_arbiter`/`anc_fxlms_24k_bram`/`cmd_live()`.

## MATLAB reference model

`matlab/gen_fxlms_online_path_id_bittrue_fs_fixed_v2.m` generates the
bit-exact Q1.23 reference vectors used by essentially every regression in
this project (`matlab/matlab_out_bittrue_fixed_v2_24k/`: `shat_final_
q23_hex.txt`, `s_true_q23_int.txt`, `x_q23_int.txt`, `d_q23_int.txt`,
`y_q23_int.txt`, `e_q23_int.txt`). `sweep_fxlms_online_path_id_bittrue_
fs_fixed_v2.m` sweeps 8k/16k/24k sampling rates. Run via
`/home/harry/bin/matlab -batch "<script_name>"` (no `.m` extension, run
from `matlab/` or with the right path). New investigation scripts (e.g.
`investigate_live_zero_output.m`) are a fast, no-RTL-needed way to check
whether observed hardware/RTL behavior even *should* match a given
scenario before spending time simulating -- but a MATLAB prediction
alone is not proof; confirm root causes at the RTL level (see below).

## The most recent significant bug (read this before touching `live`)

`live -s shat.hex` on both `kr260_anc_tool` and `kr260_axil_tool`
silently never used the loaded secondary-path coefficients: `main()`
loaded `shat` in software *before* calling `cmd_live()`, whose first
action, `safe_init()`, pulses `CW_DMA_RESET` -- resetting the whole
shared FxLMS core (`anc_fxlms_24k_bram.sv`'s `CLR_ALL` walking clear
zeroes `shat` along with everything else). With `shat=0`, the adaptive
filter can never move off zero and `y_out` stays exactly `0` forever,
regardless of input -- a longstanding bug present since live mode was
first built, not something any particular refactor introduced. Root-
caused via RTL simulation (not just the MATLAB model, which predicted
saturation and was the clue something was wrong), fixed by moving the
shat load to *inside* `cmd_live()`, right after `safe_init()` returns.
Fixed and verified (RTL sim + real hardware + full regression) in both
`kr260_anc_tool.c` and `kr260_axil_tool.c`. Full writeup:
`docs/kr260_axil_live_anc_port.md` §12. If you're debugging "live ANC
does nothing," check this fix is still in place before looking anywhere
else.

## Working conventions in this repo

- **Only commit when the user explicitly asks.** Every commit in this
  project's history has been preceded by an explicit request -- don't
  commit proactively even after finishing a verified fix.
- **Check `git status` before staging.** Other concurrent sessions
  routinely leave Vivado-regenerated artifacts dirty in the tree
  (`.xpr` files, block-design `.../ui/` cache directories, in-progress
  review docs under `docs/`) -- don't sweep those into an unrelated
  commit; stage only the files your task actually touched.
- Rebuild/verify on real aarch64 hardware whenever a fix touches
  `kr260_*_tool.c` or RTL that ships to a board -- a clean x86 compile
  is necessary but not sufficient.
- When root-causing a hardware discrepancy against a MATLAB prediction,
  prefer confirming at the RTL level (Xcelium) over trusting the MATLAB
  model alone -- the shat-persistence bug above was only nailed down by
  reproducing it in an RTL testbench.
