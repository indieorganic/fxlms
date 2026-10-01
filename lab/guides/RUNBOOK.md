# Operating the KR260 live FxLMS ANC system remotely

This is an operator runbook for `kr260_axil` -- the live FxLMS active
noise cancellation design running on a KR260 board -- written so a
Claude instance with only network access to the board (no access to
this repo checkout) can bring the system up, run it, and interpret
results. If you *do* have this repo checked out, `docs/kr260_axil_live_
anc_port.md` has the full design history and rationale; this file is the
short, practical "how do I drive it" reference.

## 1. What this system is

`kr260_axil` is a Kria KR260 FPGA design implementing:
- **Live FxLMS ANC** over real I2S audio (mic in, speaker out), with
  online secondary-path identification.
- **Live ADC->DAC loopback** (bypasses the ANC core entirely), for
  testing the raw audio path.
- **Phase 4**: a fully-digital closed-loop bit-exact regression against
  MATLAB reference vectors (no live audio needed) -- the standard
  acceptance test for the ANC core's correctness.

Everything is driven through one AXI4-Lite register bank (no DMA
anywhere in this design, deliberately) via a small command-line tool,
`kr260_axil_tool`, that already lives on each board.

**A separate, combined design, `kr260_axil_dma`, also exists** and adds
WAV record/playback (via `axi_dma`) to everything above in one
bitstream, driven by a merged tool, `kr260_anc_tool` -- see Section 7.
Sections 1-6 below describe the original `kr260_axil` design and its
`kr260_axil_tool`; both remain valid and are still deployed/used
independently.

## 2. Boards

| IP | Login | Password | Notes |
|---|---|---|---|
| `192.168.1.138` (formerly `.132`) | `ubuntu` | `kria8964` | Shared with other, unrelated projects on this board (several other firmware bundles live under `/lib/firmware/xilinx/` there -- leave them alone). |
| `192.168.2.224` | `ubuntu` | `kria8964` | Back online as of 2026-09-17 after being unreachable; also shared with other, unrelated projects (`kr260-xgspon-*`, `OLT_1` under `/lib/firmware/xilinx/` -- leave them alone). Has both `kr260_axil` and `kr260_axil_dma` deployed and verified (Section 7). |

Both run stock Ubuntu on a KR260 (kernel `5.15.0-1074-xilinx-zynqmp`).
Check which subnet is currently reachable before assuming a board is
down -- these two have been seen on different local lab subnets
(`192.168.1.0/24` and `192.168.2.0/24`) at different times, and not
always both reachable at once. Same password
for both the SSH login and `sudo`.

**Password handling**: this file carries the password in plaintext by
the repo owner's explicit choice, for direct operability on this private
lab network. Treat it accordingly if this repo or file is ever shared or
made public -- it is not a placeholder.

**SSH access**: plain `ssh ubuntu@<ip>` may prompt for a passphrase on
key auth and fail non-interactively in an unattended session. The
reliable path used throughout this project is Python's `paramiko` with
password auth, e.g.:

```python
import paramiko
c = paramiko.SSHClient()
c.set_missing_host_key_policy(paramiko.AutoAddPolicy())
c.connect("192.168.2.224", username="ubuntu", password=PASSWORD, timeout=15)  # or 192.168.1.138, whichever is reachable
stdin, stdout, stderr = c.exec_command("echo hi")
print(stdout.read().decode())
c.close()
```

Commands that need root (writing to `/lib/firmware/xilinx/`, `xmutil`,
and the register tool itself, since it `mmap`s a UIO device) go through
`sudo -S -p ''` with the password piped on stdin:

```python
stdin, stdout, stderr = c.exec_command(
    "echo " + PASSWORD + " | sudo -S -p '' <command> 2>&1")
```

## 3. What's already on each board

- App bundle: `/lib/firmware/xilinx/kr260_axil/{kr260_axil_top.bit.bin,
  kr260_axil_top.dtbo, shell.json}` -- the `xmutil loadapp`/`unloadapp`
  convention.
- Prebuilt tool: `/tmp/kr260_axil_tool` (and its source,
  `/tmp/kr260_axil_tool.c`, if you need to rebuild after a source
  change: `gcc -O2 -Wall -o kr260_axil_tool kr260_axil_tool.c -lm`).
- Phase 4 reference vectors: `/tmp/phase4_data/{shat_final_q23_hex.txt,
  s_true_q23_int.txt, x_q23_int.txt, d_q23_int.txt, y_q23_int.txt,
  e_q23_int.txt}`.
- The design is normally already loaded (check with `status` below). If
  not, or after any redeploy:

```bash
sudo xmutil unloadapp            # ignore errors if nothing was loaded
sudo xmutil loadapp kr260_axil   # -> "kr260_axil: loaded to slot 0"
```

The tool defaults to `/dev/uio5` for the register bank (`-r` overrides
this). If a command reports it can't open/mmap the device, check
`ls /sys/class/uio/*/name` for which `uioN` maps to `kr260_axil_regs` --
the number can shift if other UIO-based apps were loaded first.

## 4. Always start here: a safe, read-only check

**Before running anything that writes registers**, run these two --
they're bare/read-mostly and match the discipline this board's own
development history established (earlier hand-written AXI4-Lite RTL on
this same board hung the whole bus fabric on bad register accesses, not
recoverable short of a power cycle):

```bash
sudo /tmp/kr260_axil_tool status
sudo /tmp/kr260_axil_tool selftest
```

`status` output looks like:
```
version=0x46584c31 (ok)
audio_clk_locked=1 adc_ovf=0 adc_udf=0 dac_ovf=0 dac_udf=0
id_completed=0 live_faults=0x0
adc_peak_q23=0 dac_peak_q23=0
capture_drop_count=0
```
`version` should read `0x46584c31` ("ok"); `audio_clk_locked` should be
1. If either is wrong, stop and investigate before doing anything else
(wrong bitstream loaded, or a hardware/clocking problem).

`selftest` writes a few scratch registers and reads them back; it should
end with `SELFTEST_PASS`.

## 5. Command reference

Full usage (`/tmp/kr260_axil_tool` with no args also prints this):

```
kr260_axil_tool clock-check
kr260_axil_tool status
kr260_axil_tool selftest
kr260_axil_tool version-loop [n]
kr260_axil_tool monitor -t seconds
kr260_axil_tool identify -t seconds [-o shat.hex]
kr260_axil_tool live -t seconds [-g gain-q23] [-l limiter-q23] [-R ramp-step] [-s shat.hex]
kr260_axil_tool loopback -t seconds [-E] [-g gain-q23] [-l limiter-q23] [-R ramp-step]
kr260_axil_tool load-shat -s shat.hex
kr260_axil_tool phase4 -k shat.hex -p s_true.txt -x x.txt -d d.txt -y y_ref.txt -e e_ref.txt
```

- `clock-check`: confirms the audio clock is locked. Quick smoke test.
- `status`: one-shot snapshot (see above).
- `selftest`: bare register read/write round-trip, no audio involved.
- `version-loop [n]`: reads the version register `n` times (default
  5000) as a stress/stability check -- should never mismatch.
- `monitor -t seconds`: polls `status` every second for the given
  duration -- useful for watching ADC/DAC peak levels or fault flags
  live without changing any mode.
- `identify -t seconds [-o shat.hex]`: runs online secondary-path
  identification for the given duration (mic must be capturing a probe
  signal through the real acoustic path), optionally saving the learned
  `shat` coefficients to a hex file for later reuse.
- `live -t seconds [-g gain-q23] [-l limiter-q23] [-R ramp-step] [-s
  shat.hex]`: runs live FxLMS ANC for the given duration. `-g` sets
  output gain in Q1.23 fixed point (`1<<23` = unity, the default). `-s`
  preloads a previously-identified `shat` instead of starting from
  scratch. **This drives the real speaker** -- expect audible antinoise
  output.
- `loopback -t seconds [-E] [-g ...] [-l ...] [-R ...]`: direct ADC->DAC
  passthrough, bypassing the ANC core entirely (tests the raw I2S path).
  `-E` selects the error-mic channel instead of the reference-mic
  channel. **Caution**: at unity gain with the mic and speaker in normal
  proximity, this builds real acoustic feedback -- peak levels climb
  over tens of seconds. Prefer short runs (`-t 3` to `-t 5`) or reduced
  gain (`-g`) for anything longer.
- `load-shat -s shat.hex`: loads a secondary-path coefficient file into
  the core without running anything else.
- `phase4 -k ... -p ... -x ... -d ... -y ... -e ...`: the digital
  closed-loop bit-exact regression, **no live audio involved** --
  submits all 48000 samples from `-x`/`-d` through the shared core and a
  digital model of the secondary path (`-p` = the plant coefficients),
  comparing the resulting `y`/`e` against the `-y`/`-e` reference files.

  Run it as:
  ```bash
  cd /tmp && sudo ./kr260_axil_tool phase4 \
    -k phase4_data/shat_final_q23_hex.txt \
    -p phase4_data/s_true_q23_int.txt \
    -x phase4_data/x_q23_int.txt \
    -d phase4_data/d_q23_int.txt \
    -y phase4_data/y_q23_int.txt \
    -e phase4_data/e_q23_int.txt
  ```
  Expected output on a healthy board:
  ```
  loading 750 shat coefficients...
  loading 750 digital-plant (s_test) coefficients...
  running 48000 samples...
  Y_COMPARE total=48000 mismatches=0
  E_COMPARE total=48000 mismatches=0
  PHASE4_CLOSED_LOOP: PASS
  ANC_PERFORMANCE: disturbance_rms=4671636.8 residual_rms(hw)=914232.7 residual_rms(matlab_ref)=914232.7 output_rms(hw)=1040377.8
  ANC_PERFORMANCE: attenuation(hw)=14.17 dB  attenuation(matlab_ref)=14.17 dB
  ```
  `PHASE4_CLOSED_LOOP: FAIL` with any nonzero mismatch count means a real
  regression -- don't dismiss small mismatch counts as noise; this test
  is designed to be exactly reproducible bit-for-bit. The `ANC_PERFORMANCE`
  line reports actual noise attenuation in dB even when there's a
  mismatch, which is useful context (a handful of LSB-level mismatches
  can still correspond to a negligible dB-scale difference) but does not
  substitute for a clean PASS. Takes about 15-30 seconds; the register
  bank is otherwise idle throughout, no speaker output.

  The core auto-restores to live mode (mode 2) after `phase4` finishes,
  so it's always safe to run `live`/`loopback` right after.

  If `/tmp/phase4_data/` is missing or you suspect it's stale, the
  authoritative copies live in this repo at
  `matlab/matlab_out_bittrue_fixed_v2_24k/{x,d,s_true,y,e}_q23_int.txt`
  and `shat_final_q23_hex.txt` -- copy all six files over via `sftp`/`scp`.

## 6. Redeploying a new build

If the RTL or `kr260_axil_tool.c` changes in this repo and needs to go
onto a board:

1. **Rebuild the bitstream** (from `kr260_dma/fpga/` in this repo):
   ```bash
   vivado -mode batch -source build_axil.tcl -log build_axil.log
   ```
   Watch for `SYNTH_OK`, `IMPL_OK`, `BUILD_AXIL_DONE` in the log (grep
   for these anchored to start-of-line -- Vivado echoes the script's own
   comments containing these same strings, which is a false-positive
   trap if you grep unanchored).

2. **Regenerate the device tree** (only needed if the register bank's
   port list changed; the `.bit.bin` alone is enough for a pure RTL
   logic change with the same ports):
   ```bash
   cd dts_gen_axil && xsct gen_dt.tcl
   ```
   Then **manually patch** `kr260_axil_platform/psu_cortexa53_0/
   device_tree_domain/bsp/pl.dtsi`: XSCT's auto-generated node for the
   register bank needs its `compatible` string replaced with
   `"generic-uio"` and the `clock-names`/`clocks` lines removed (XSCT
   emits a project-specific `xlnx,...` compatible string that the
   generic UIO driver doesn't match), e.g.:
   ```dts
   kr260_axil_regs_0: kr260_axil_regs@80000000 {
       compatible = "generic-uio";
       reg = <0x0 0x80000000 0x0 0x1000>;
   };
   ```
   Then compile it: `dtc -@ -O dtb -i . pl.dtsi -o pl.dtbo` (run from the
   `bsp` directory so relative includes resolve).

3. **Assemble the app bundle**:
   ```bash
   cp kr260_axil/kr260_axil.runs/impl_1/kr260_axil_top.bin \
      app_axil/kr260_axil_top.bit.bin
   cp dts_gen_axil/kr260_axil_platform/psu_cortexa53_0/device_tree_domain/bsp/pl.dtbo \
      app_axil/kr260_axil_top.dtbo
   ```

4. **Deploy to a board**: copy `kr260_axil_top.bit.bin` and
   `kr260_axil_top.dtbo` (and `kr260_axil_tool.c`, rebuilding it on-board
   with `gcc`, if the tool changed too) over `sftp`, then:
   ```bash
   sudo xmutil unloadapp
   sudo cp kr260_axil_top.bit.bin kr260_axil_top.dtbo /lib/firmware/xilinx/kr260_axil/
   sudo xmutil loadapp kr260_axil
   ```
   Immediately re-run `status`/`selftest` (Section 4) before anything
   else.

## 7. Combined ANC + WAV app (`kr260_axil_dma`)

`kr260_axil_dma` merges everything in `kr260_axil` (live ANC, live
loopback, Phase 4 regression) with `kr260_audio`'s WAV record/playback
(`axi_dma`) into one bitstream, sharing the same physical Pmod I2S2
front end. One active mode at a time, selected by the (now 3-bit)
`CW_MODE` register: `MODE=2` (live ANC/loopback, the default),
`MODE=1` (Phase 4 closed-loop), `MODE=4` (WAV record/playback) --
selecting `MODE=4` structurally forces the shared FxLMS core idle
(`SW_CORE_IDLE` reads set), it cannot run or contend for anything while
WAV mode is active. Full design writeup:
`docs/kr260_axil_live_anc_port.md` §11. Architecture, block diagrams,
RTL file guide, and Vivado build flow:
`docs/kr260_axil_dma_design_report.md`.

- App bundle: `/lib/firmware/xilinx/kr260_axil_dma/
  {kr260_axil_dma_top.bit.bin, kr260_axil_dma_top.dtbo, shell.json}`.
  Load with `sudo xmutil loadapp kr260_axil_dma` (as usual, `unloadapp`
  first if something else is loaded).
- Tool: `kr260_anc_tool` (merges `kr260_axil_tool.c` +
  `kr260_audio_tool.c`, source at `kr260_dma/sw/kr260_anc_tool.c` in
  this repo). Convenience wrapper scripts (uio autodetection, a
  regression runner, and ANC identify/live automation for trying the
  system with a real live signal) are tracked at
  `lab/scripts/board_scripts/` -- deploy that directory's contents to
  `~/kr260_axil_dma/scripts/` on the board; see its own `README.md` for
  the full bundle layout and usage. **This design uses two UIO devices**
  -- one for the register bank, one for `axi_dma` -- and, like `kr260_axil_tool`, the
  device numbers are **not fixed**; check `/sys/class/uio/uio*/name`
  after every load rather than trusting the tool's compiled-in
  defaults (`-r`/`-u` override them). On board `192.168.1.132`, a
  representative mapping observed was `uio5`=`axi_dma_0`,
  `uio6`=`kr260_axil_regs`; on `192.168.2.224` it was `uio5`=`dma`,
  `uio6`=`kr260_axil_regs` -- do not assume either holds on other boards
  or after other apps have been loaded first.
- **Deployed and verified on `192.168.2.224`** (2026-09-17, after this
  board came back online): app bundle assembled at
  `~/kr260_axil_dma/` per `lab/scripts/board_scripts/README.md`'s
  layout, `u-dma-buf` loaded, `kr260_anc_tool` rebuilt on-device
  (includes the `live -s shat.hex` persistence fix, Section 12 of
  `docs/kr260_axil_live_anc_port.md`). Full regression passed:
  `selftest` PASS; `phase4` bit-exact (0 mismatches, 14.17 dB
  attenuation, matching the MATLAB reference); live `loopback`
  bit-exact (`adc_peak_q23==dac_peak_q23`, `live_faults=0x0`); `play`,
  `record`, and `wav-loopback` all completed cleanly with no sign of
  the DMA-hang board-state issue described below. Note: `load_app.sh`/
  `run_regression.sh`'s own internal (unpiped) `sudo` calls fail in a
  non-interactive session (see Section 8's `~` expansion note, same
  root cause -- no TTY/askpass for the password prompt); ran the
  equivalent commands individually with `sudo -S` piping instead.
- All `kr260_axil_tool` commands (Section 5) work identically under
  `kr260_anc_tool`, same flags, same output.
- `live-record -t <1..24> -s shat.hex -o <base> [-g gain-q23]` keeps the
  raw stereo ADC-to-DDR record path active while live FxLMS runs. It
  captures three seconds of ANC-off baseline, `-t` seconds of live ANC,
  then three seconds of baseline (30 seconds maximum total). It writes
  `<base>_left.wav`, `<base>_right.wav`, and `<base>_markers.txt`; the
  marker file gives the first and last ANC-on frame indices. The tool
  rejects DMA errors, record FIFO overflow, ANC faults, clock loss, and
  missing/fragmented markers. Use a `shat` identified for the physical
  acoustic path, and consult
  `lab/guides/ONE_BOARD_LIVE_CAPTURE_TEST_PLAN.md` for the lab sequence.
- The combined tool accepts `--ref-gain X` and `--err-gain X` on live,
  live-record, identify, monitor, and loopback commands with the gain-enabled
  bitstream (unsigned Q16.16 registers at 0x98/0x9C; X=0..16, default 1).
  Each input saturates to signed 24-bit after scaling. Calibrate from raw
  `record`/`live-record` WAV peaks, preferably attenuating the stronger input;
  raw DMA recordings are not scaled. Use identical gain settings during
  secondary-path identification and live ANC. `status` reads both gains back.
  `identify` now unmutes its DAC probe at a default Q1.23 output gain of
  4194304 (0.5); `-g` overrides it. Require nonzero `dac_peak_q23` and
  `live_faults=0` before using the resulting `shat`. Match the same output
  gain during live ANC. The processing fault deadline is 4096 PL cycles so
  the ID core's measured ~3822-cycle work fits below the ~4167-cycle audio
  period. Reidentify if host full-duplex streams are restarted or their
  buffering changes.
- WAV commands (from `kr260_audio_tool`, Section 6 of `LAB_GUIDE.md`)
  work the same way, with one renamed command: the WAV file loopback is
  `wav-loopback` (not `loopback`, which is taken by the live ADC->DAC
  passthrough). `play`/`record` are unchanged. Each WAV command
  switches `CW_MODE` to 4 on entry and restores it to 2 on exit --
  `status`/`selftest` are safe to run in between.
- **If `record`/`wav-loopback` hang** (DMA `S2MM_DMASR` stuck at
  `0x00000000`, never Idle/Halted/error): this has been seen on board
  `192.168.1.132` and was decisively isolated to be a **board-state
  issue, not a design bug** -- the original, unmodified `kr260_audio`
  bitstream failed identically on the same board, `play` (MM2S/
  DDR-read) was unaffected throughout, and the BD's `Data_MM2S`/
  `Data_S2MM` address maps are byte-identical (ruled out as the cause).
  Since `axi_dma` is pure PL logic fully reset on every bitstream
  reprogram, the fact that this survived an `unloadapp`/`loadapp` cycle
  (and even a full rebuild+redeploy) pointed at board state that
  outlives PL reconfiguration -- likely PS-side HP0 port configuration
  left over from one of this board's other, unrelated firmware loads
  (Section 2), or a bus wedge of the kind Section 8 already covers.
  **A physical power cycle of the board cleared it** -- confirmed via a
  clean full regression (`record`, `phase4`, `play`, `wav-loopback`,
  live `loopback`) immediately after. If you hit this, try a power
  cycle before suspecting the combined design; full details in
  `docs/kr260_axil_live_anc_port.md` §11.

## 8. Troubleshooting notes

- `version` reads something other than `0x46584c31`: the wrong
  bitstream is loaded, or the app didn't reload cleanly -- `unloadapp`
  then `loadapp` again and recheck.
- `audio_clk_locked=0`: clocking problem, not a register/software issue
  -- check nothing else is fighting for the same clock resources
  (unlikely unless another app bundle is also loaded).
- A register command hangs and doesn't return: **do not** try to kill
  and retry blindly -- a bad AXI4-Lite transaction can wedge the whole
  bus fabric on this hardware, which only a power cycle clears. Stop and
  report back rather than repeating the same command.
- `loopback` peak levels climbing over a run: expected acoustic feedback
  at higher gains/durations, not a fault, as long as `adc_peak_q23`
  exactly tracks `dac_peak_q23` (bit-exact passthrough) and
  `live_faults` stays `0x0`.
- Running `scripts/load_app.sh` (or any board script that internally does
  `sudo insmod ~/udmabuf/...`) via a wrapper that already elevates the
  *entire* command to root (e.g. `echo PASSWORD | sudo -S bash -c
  "<script>"`, the Section 2 pattern applied to a whole script instead of
  one command) breaks `~` expansion: it resolves to `/root`, not
  `/home/ubuntu`, so `insmod` fails with "No such file or directory" even
  though `~ubuntu/udmabuf/u-dma-buf.ko` is right there. Either invoke the
  script as `ubuntu` and let its own internal `sudo` calls prompt (fine
  interactively; needs passwordless sudo or per-command `-S` piping for
  unattended use), or just run the equivalent commands individually with
  the explicit `/home/ubuntu/...` path instead of `~`.
