# kr260_axil_dma board scripts

Operator convenience scripts for running `kr260_axil_dma` directly on a
board, without going through this repo checkout for every command. Full
design writeup: `docs/kr260_axil_live_anc_port.md` section 11. Full
operator reference: `kr260_dma/fpga/RUNBOOK.md` section 7,
`kr260_dma/fpga/LAB_GUIDE.md`.

These scripts assume they live alongside the deployed bundle on the
board, at `~/kr260_axil_dma/scripts/` (i.e. one level under the bundle
root, next to `kr260_anc_tool`, `app/`, `phase4_data/`). They are
generic (no hardcoded UIO numbers, no hardcoded board IP) so the same
copy works on any board.

## Assembling a board bundle from this repo

```
~/kr260_axil_dma/
├── kr260_anc_tool.c          <- kr260_dma/sw/kr260_anc_tool.c (compile on-board)
├── app/
│   ├── kr260_axil_dma_top.bit.bin  <- kr260_dma/fpga/app_axil_dma/kr260_axil_dma_top.bit.bin
│   ├── kr260_axil_dma_top.dtbo     <- kr260_dma/fpga/app_axil_dma/kr260_axil_dma_top.dtbo
│   └── shell.json                  <- kr260_dma/fpga/app_axil_dma/shell.json
├── phase4_data/               <- matlab/matlab_out_bittrue_fixed_v2_24k/{shat_final_q23_hex,
│                                  s_true_q23_int,x_q23_int,d_q23_int,y_q23_int,e_q23_int}.txt
├── tone_1khz.wav              <- any short 24kHz mono 24-bit test tone (not tracked here)
└── scripts/                   <- this directory
```

```bash
sudo -S ./kr260_anc_tool.c   # (compile on the board)
gcc -O2 -Wall -Wextra -o kr260_anc_tool kr260_anc_tool.c -lm -lpthread
```

## Scripts

- `find_uio.sh` -- detects which `/dev/uioN` nodes are the register bank
  and `axi_dma` right now (**not fixed** -- shifts with load order/other
  apps, see RUNBOOK.md section 7). `eval "$(scripts/find_uio.sh)"` sets
  `$REG_UIO`/`$DMA_UIO` for the other scripts and for direct
  `kr260_anc_tool -r/-u` use.
- `load_app.sh` -- installs the app bundle, loads `u-dma-buf` if needed,
  `xmutil unloadapp`/`loadapp kr260_axil_dma`, prints the resulting UIO
  mapping.
- `quickcheck.sh` -- fast, safe `status` + `selftest` only. Run this
  first, always, before anything else (RUNBOOK.md section 4 discipline).
- `run_regression.sh [--skip-record]` -- full regression (selftest,
  phase4, live loopback, play, record, wav-loopback), PASS/FAIL summary.
  `--skip-record` skips the DMA-write steps if this board's `axi_dma`
  S2MM channel is currently wedged (see below).
- `anc_preflight.sh` -- automates the safe part of `LAB_GUIDE.md`'s
  bring-up checklist: status/selftest/clock-check + a 5s ambient-level
  sanity check (reference mic nonzero, DAC silent at rest).
- `anc_monitor.sh [seconds]` -- live status polling, e.g. for the
  physical channel-mapping tap test (LAB_GUIDE.md section 2).
- `anc_identify.sh [seconds] [out.hex]` -- runs online secondary-path
  identification (default 30s), saves the learned coefficients to
  `shat/shat_<timestamp>.hex` and `shat/latest.hex`. No external
  stimulus needed -- the core plays its own probe signal.
- `anc_live.sh [seconds] [shat.hex] [-- extra args]` -- runs live FxLMS
  ANC (default 15s) using `shat/latest.hex` unless a different file is
  given. **Drives the real speaker.**
- `anc_run.sh [identify-seconds] [live-seconds] [--yes]` -- chains
  preflight -> identify -> live with a confirmation prompt between each
  step; `--yes` runs straight through.
- `cal_monitor.sh [seconds]` -- like `anc_monitor.sh`, but reformats
  `adc_peak_q23`/`dac_peak_q23` as %FS and dBFS instead of a raw
  integer, for the host-injected reference/error level-alignment
  procedure (LAB_GUIDE.md section 7).
- `cal_live.sh [seconds] [shat.hex]` -- like `anc_live.sh`, but defaults
  to `phase4_data/shat_final_q23_hex.txt` (the pre-trained coefficients
  the `calibration_anc_demo` WAV content was validated against in
  Phase4) instead of `shat/latest.hex` -- use this one for LAB_GUIDE.md
  section 7's injected-signal test, `anc_live.sh` for a normal live-mic
  session with your own identified shat.

## Quick start

```bash
cd ~/kr260_axil_dma
scripts/load_app.sh        # only needed if not already loaded
scripts/quickcheck.sh      # fast sanity check
scripts/run_regression.sh  # full regression with a PASS/FAIL summary
```

## Trying ANC with a live signal

With mics and a speaker physically connected (LAB_GUIDE.md sections 1-2):

```bash
cd ~/kr260_axil_dma
scripts/anc_run.sh 30 15   # preflight, then 30s identify, then 15s live ANC
```

or step by step:

```bash
scripts/anc_preflight.sh          # bring-up checks + ambient level sanity check
scripts/anc_monitor.sh 5          # optional: tap each mic, confirm channel mapping
scripts/anc_identify.sh 30        # secondary-path ID -> shat/latest.hex
scripts/anc_live.sh 15            # run live ANC using shat/latest.hex
```

`identify` and `live` both drive the real DAC/speaker -- expect audible
output. Re-run `anc_identify.sh` whenever the physical setup changes
(mic/speaker moved, different room); `shat` models that specific
acoustic path and goes stale once the geometry changes.

## If `record`/`wav-loopback` hang

Symptom: the command hangs or fails with `record DMA failed at frame 0`,
and a raw register check shows the DMA's `S2MM_SR` stuck at `0x0`
(neither Halted nor Idle). This has been seen before and was root-caused
to board state that survives an `xmutil unloadapp`/`loadapp` cycle (and
even a full bitstream rebuild) -- **not** a bug in this design. A
physical power cycle of the board cleared it last time. See
`docs/kr260_axil_live_anc_port.md` section 11 for the full investigation.
`play` (DMA read side) and everything else are unaffected by this even
when it happens.
