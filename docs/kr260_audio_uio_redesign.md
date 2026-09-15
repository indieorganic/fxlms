# KR260 UIO-Driven Audio Redesign

## 1. Purpose

This document records the redesign of `kr260_dma` from an `axi_mcdma` +
kernel-module architecture to a UIO-driven design ported from the proven
`fpga/audio_dma` (zu15mini) platform: a plain `axi_dma` IP in Simple
(non-SG) mode, driven entirely from userspace, with no `dmaengine` kernel
driver involved anywhere in the data path. Goal: play and record WAV files
on the KR260 through a real stereo Pmod-I2S2 codec, using only UIO device
nodes from userspace.

Result: playback, record, and full DAC-to-ADC electrical loopback all
verified working on real hardware (board `192.168.2.226`). See section 6.

## 2. Architecture

Ported verbatim from `fpga/audio_dma`'s zu15mini RTL (`rtl/audio_clk_gen.sv`,
`i2s_rx.sv`, `i2s_tx.sv`, `audio_dac_cdc_upsample.sv`, `i2s_playback_stream.sv`,
`audio_cdc_fifo.sv`, `dma_reset_ctrl.sv`), unmodified:

- A 2-output MMCM (`clk_wiz_audio`) generates `audio_clk` (~24.576 MHz,
  RX/record domain) and `audio_clk_tx` (~49.152 MHz, TX/playback domain)
  from KR260's 25 MHz oscillator (pin C3), at an exact 2:1 ratio.
  MMCME4 only supports fractional CLKOUT divide on CLKOUT0, so the higher
  TX rate is placed there with a `.5`-ending fractional divide (29.5),
  guaranteeing the doubled CLKOUT1 divide (59) lands on an exact integer.
- `audio_clk_gen` derives MCLK/BCLK/LRCLK (`/4`, `/16`, `/1024`) from each
  domain, giving ~24 kHz RX and ~48 kHz TX frame rates.
- `i2s_rx`/`i2s_tx` are continuous, non-AXI4-Stream I2S serializers.
- `audio_dac_cdc_upsample` does a 2x zero-order-hold upsample from the RX
  rate to the TX rate (holds each RX sample for two TX frames), relying on
  the exact 2:1 clock ratio above.
- `i2s_playback_stream` / `i2s_record_stream` bridge `pl_clk`-domain AXI4-
  Stream beats to/from the `audio_clk`-domain sample stream. Frame format:
  one 64-bit beat per stereo frame, left in bits `[23:0]`, right in bits
  `[55:32]`. `i2s_record_stream` is new (mirrors `i2s_playback_stream` for
  the reverse direction); see section 4 for a real bug found in it during
  unit testing.
- One stereo Pmod-I2S2 board on PMOD1 (real stereo DAC+ADC on one I2S bus)
  -- not a two-separate-mono-codec layout.
- `axi_dma` (`c_include_sg=0`, 64-bit data width) is exposed via UIO
  (`generic-uio` device-tree override, overriding the auto-detected
  `xlnx,axi-dma-7.1` compatible string so the mainline `xilinx_dma` driver
  never binds it) and driven directly from userspace: `sw/kr260_audio_tool.c`
  mmaps its raw AXI-Lite register window and polls `MM2S_SR`/`S2MM_SR`
  directly, matching `fpga/audio_dma`'s `sw/i2s_wav_tool.c` exactly.
- The DMA source/destination buffer is a `u-dma-buf` (github.com/ikwzm/
  udmabuf) allocation -- a physically-contiguous, userspace-mappable buffer
  with its physical address in `/sys/class/u-dma-buf/<name>/phys_addr`.
  This replaces `fpga/audio_dma`'s PetaLinux reserved-memory UIO buffer,
  which has no equivalent on KR260's stock Ubuntu/xmutil image for a
  dynamically loaded overlay app.
- Control/status: a plain Xilinx `axi_gpio` (dual-channel: 4-bit output,
  8-bit input), not a hand-written AXI4-Lite register block. See section 4
  for why.

Control bit map (`gpio_ctrl_out`, axi_gpio channel 1, `GPIO_DATA`):

| Bit | Signal |
|---|---|
| 0 | `AUDIO_ENABLE` |
| 1 | `REPLAY_ENABLE` |
| 2 | `RECORD_ENABLE` |
| 3 | `DMA_RESET` (resets the custom RTL's `dma_resetn` domain only, not the `axi_dma` IP itself) |

Status bit map (`gpio_status_in`, axi_gpio channel 2, `GPIO2_DATA`):

| Bit | Signal |
|---|---|
| 0 | `audio_clk_locked` |
| 1 | `playback_fifo_overflow` |
| 2 | `playback_fifo_underflow` |
| 3 | `record_fifo_overflow` |
| 4 | `record_fifo_underflow` |

Plain `axi_gpio` has no sticky/clear-on-write latch, so these are live
levels, not the sticky-until-cleared semantics a bespoke register block
could offer. Acceptable for a tool whose main use is a pass/fail check
right after a play/record run, not a long-run monitor.

## 3. Toolchain / build pipeline

- `kria_base_v2.tcl` creates the `kr260_audio` Vivado project (part
  `xck26-sfvc784-2LV-c`).
- `extend_bd_audio.tcl` (plus follow-up fix scripts, see section 4) builds
  the block design: `axi_dma` on `M_AXI_HPM0_FPD`, and `axi_gpio` for
  control/status, both bridged through `ps8_0_axi_periph` to plain
  `generic-uio` device-tree nodes.
- `create_clk_wiz_audio2.tcl` creates the 2-output `clk_wiz_audio` IP.
- `add_sources_audio.tcl` adds the RTL and sets `kr260_top` as top module.
- `kr260_top_audio.xdc` has the PMOD1/oscillator pin constraints.
- `build_audio.tcl` runs synth + impl + bitstream (`BIN_FILE` property set
  so `write_bitstream` also emits a raw `.bin`).
- `export_xsa_audio.tcl` / `dts_gen_audio/gen_dt.tcl` export the XSA and
  run DTG to produce `pl.dtsi`, which is then hand-edited to override the
  `compatible` string of the `axi_dma` and `axi_gpio` nodes to
  `"generic-uio"` (stripping their IP-specific properties), then compiled
  with `dtc -@ -O dtb -i <bsp_dir> pl.dtsi -o pl.dtbo`.
- `app_audio/{kr260_audio_top.bit.bin, kr260_audio_top.dtbo, shell.json}`
  is the `xmutil loadapp`/`unloadapp` app bundle (installed under
  `/lib/firmware/xilinx/kr260_audio/` on the board).
- On the board: `u-dma-buf` is built out-of-tree from
  `~/udmabuf/u-dma-buf.c` (standard out-of-tree kernel module Makefile) and
  loaded with `insmod u-dma-buf.ko udmabuf0=4194304` (4 MB buffer). This
  does not persist across reboots and must be reloaded each boot.

## 4. Debugging journey: the custom control register hang

The first working version used a hand-written `kr260_audio_ctrl_regs.sv`
AXI4-Lite register bank for control/status (SCRATCH/VERSION/DMA_RESET/
AUDIO_ENABLE/AUDIO_STATUS/REPLAY_ENABLE/RECORD_ENABLE registers). It passed
its own Xcelium unit testbench perfectly, but **hung the whole board on the
very first hardware access** -- including a bare, read-only register read
with no writes at all. This happened five times across several rebuild/
reroute attempts (each requiring a physical power-cycle; `timeout`/`SIGKILL`
could not recover it, since the underlying AXI4 transaction itself hangs
the bus fabric, not just the calling process).

Real, confirmed bugs were found and fixed along the way (a floating
`M_AXI_CTRL` external port from an `apply_bd_automation` quirk that
doesn't actually wire external-interface connections; a duplicate/stale
address segment from `delete_bd_objs`/`create_bd_addr_seg` not fully
purging the segment registry; a spurious `clocking1`/"PL1" device-tree
node tied to `M_AXI_HPM1_FPD`, which motivated rerouting to
`M_AXI_HPM0_FPD`) -- but the hang persisted even after every one of these
was fixed.

**Isolation test**: added a real, hardened Xilinx `axi_gpio` IP on the
exact same bridging path (`M_AXI_HPM0_FPD` -> `ps8_0_axi_periph`,
`generic-uio` override, same UIO+mmap+read technique). It read cleanly on
the first try. This proved the bug was specific to the custom
`kr260_audio_ctrl_regs.sv` RTL's real-hardware behavior -- not the BD
wiring, address map, HPM0/HPM1 routing, or the UIO mechanism, all of which
were independently confirmed correct by the same test. The root cause
inside the custom RTL was never further debugged; it was replaced outright
with `axi_gpio` (section 2), which has since run for the entire play/
record/loopback test campaign with zero hangs.

A second, smaller bug was found while adding a `loopback` command to the
tool (section 6): `axi_dma`'s Reset (RS) bit in *either* channel's control
register resets the **entire IP core**, not just that channel (documented
in Xilinx PG021). The original `mm2s_transfer`/`s2mm_transfer` reset their
own channel before every single transfer -- harmless for the sequential-
only `play`/`record` commands, but fatal for a concurrent play+record
loopback, since each thread's per-transfer reset silently destroyed the
other thread's in-flight transfer. Fixed by resetting the core once up
front for `loopback` and running both channels reset-free afterward
(`do_reset` parameter on both transfer functions).

A third, latent bug (found by inspection, not yet hit in practice): the
`i2s_record_stream.sv` port initially lacked the `rd_pending` race-
avoidance flop present in `i2s_playback_stream.sv`, causing the first
sample to be silently dropped via a double-pop race before `m_tvalid` was
ever observed. Fixed by adding the same flop pattern.

## 5. Unit verification

Five Xcelium unit testbenches, all passing (`fpga/sim/run_units.sh`):

- `tb_i2s_playback_stream.sv` (copied from zu15mini, unmodified)
- `tb_audio_dac_cdc_upsample.sv` (copied from zu15mini, unmodified)
- `tb_i2s_record_stream.sv` (new -- caught the `rd_pending` bug above)
- `tb_kr260_audio_ctrl_regs.sv` (new; the module it tests was later
  discarded per section 4, but the testbench remains as a record of what
  passed in simulation despite the real-hardware hang)

## 6. Hardware verification

All tests run against board `192.168.2.226` (`ubuntu` user), app
`kr260_audio` loaded via `xmutil loadapp`.

1. **Bare register reads/writes** on the `axi_gpio` control/status block:
   clean, no hangs.
2. **DMA register reads**: `MM2S_SR`/`S2MM_SR` = `0x1` (Halted, correct
   idle state).
3. **`kr260_audio_tool play`**: played a 24 kHz mono WAV file to
   completion, no hang.
4. **`kr260_audio_tool record`**: captured real ambient microphone audio
   (RMS ~200-250, ~99% nonzero samples, no clipping) to a correctly-sized
   WAV file. Saved to `wav/board_captures/mic_test_{left,right}.wav`.
5. **`kr260_audio_tool loopback`** (new command, section 7): played a
   440 Hz test tone while simultaneously recording, with a real electrical
   wire between the Pmod-I2S2 DAC output and ADC input. FFT of the capture
   shows one dominant, undistorted spike at exactly 440.0 Hz (RMS ~6388
   during playback vs. ~98 in the silent tail -- a ~65x drop), peak
   amplitude at ~29% of full 24-bit scale (no clipping). Saved to
   `wav/board_captures/loop_test2_{left,right}.wav`. A first loopback
   attempt before the wire was connected showed a much weaker (~18x lower
   RMS), non-tonal ~207 Hz artifact that tracked playback timing but was
   acoustic/electrical noise pickup, not the real signal -- resolved once
   wired.

Board uptime was unbroken across the entire successful test campaign
(no crashes since the `axi_gpio` swap).

## 7. `kr260_audio_tool` usage

```
kr260_audio_tool play -i input.wav [-t timeout-ms] [-V volume-percent]
kr260_audio_tool record -o output.wav -n frames [-B 16|24]
kr260_audio_tool loopback -i input.wav -o output.wav [-B 16|24] [-T tail-ms]
```

WAV playback/recording is fixed at 24 kHz mono/stereo 16/24-bit PCM.
`record`/`loopback` each write two mono files, `<output>_left.wav` and
`<output>_right.wav`. `loopback` plays `-i` while recording concurrently,
for round-trip DAC-to-ADC testing; it requires a real electrical (or
acoustic) path from the DAC output back to the ADC input to capture
anything meaningful. Default UIO/udmabuf device paths (`-c`/`-u`/`-b`/`-s`
override them): control `/dev/uio6`, DMA `/dev/uio5`, buffer
`/dev/udmabuf0` / `/sys/class/u-dma-buf/udmabuf0`.

`play -V` is a **software** volume control (100 = unity/default, e.g. `-V
25` for quarter volume, `-V 150` for 150%, clamped to full scale) --
there is no gain stage anywhere in this design's RTL (the playback path
is a plain `axi_dma` -> `i2s_playback_stream` -> `i2s_tx` passthrough), so
`cmd_play` scales each 24-bit PCM sample in software before it's written
to the DMA buffer. Verified on real hardware: 25% vs. 100% volume played
back with a clearly audible level difference on the same 1kHz test tone.

## 8. Known limitations

- `u-dma-buf` must be reloaded after every board reboot (not persisted via
  a systemd unit or similar).
- Status bits have no sticky-fault latch (section 2); a transient
  overflow/underflow can deassert again before software polls it.
- `loopback`'s per-frame software-paced `S2MM` capture (`RECORD_CHUNK_
  FRAMES=1`, since the record path asserts `TLAST` every frame) adds
  measurable software overhead per sample; it was sufficient for the 440 Hz
  test tone but has not been characterized at higher signal frequencies or
  under system load.

## 9. Handover: `play` silent on some files, playback FIFO underflow (open, 2026-09-15)

Remote debugging session on `192.168.1.112` (board had rebooted; `/tmp` and
`u-dma-buf` were gone and had to be rebuilt/reloaded from scratch -- the
"reload after every reboot" limitation in section 8 above is real and was
hit directly). Summary for whoever picks this back up:

**Symptom**: `kr260_audio_tool play -i capture_left.wav` (a 30s, 720000-
frame real mic recording made this same session) consistently ran to
completion (`exit 0`, no stderr) but produced **no audible output**. A
freshly-generated 3s 1kHz full-scale tone WAV played back fine and was
audible.

**Ruled out**:
- Not a hardware/wiring problem -- confirmed by swapping to the `kr260_axil`
  bitstream and running its `loopback` command (live ADC->DAC passthrough,
  no DMA/WAV involved at all): `adc_peak_q23`/`dac_peak_q23` tracked
  bit-exact and the operator confirmed it was audible. The Pmod I2S2
  DAC/amp/speaker chain works.
- Not a DMA transfer failure -- `mm2s_transfer()` never returned an error
  for any play attempt, including the silent `capture_left.wav` one.

**Root cause found**: `cmd_play()` (`sw/kr260_audio_tool.c`, originally
around line 179-184) calls `wait_lock()` to check
`STATUS_BIT_AUDIO_CLK_LOCKED` but never reads
`STATUS_BIT_PLAYBACK_OVERFLOW`/`STATUS_BIT_PLAYBACK_UNDERFLOW` from the
same `gpio_status_in` word -- so a playback FIFO underflow (the DAC CDC
falling back to its held-at-reset silence default, per `kr260_top.sv`'s
`audio_dac_cdc_upsample_i` comment in section 6/RTL) was structurally
invisible to the tool; it would report success regardless.

**Fix applied so far (diagnostic only, not a real fix)**: `cmd_play()` now
accumulates `status_read()` across the whole transfer loop and tail-out
wait (status bits are live/non-sticky per section 8, so a one-shot read
after the loop could miss a transient fault) and prints
`playback status (accumulated over run): clk_locked=.. overflow=.. underflow=..`
to stderr before returning. Confirmed on hardware:
- `capture_left.wav` (the silent one): `underflow=1`.
- `tone_1khz.wav` (the audible one): `underflow=0`.

**Still open** -- the actual underflow root cause in the playback path
(`i2s_playback_stream.sv` -> `audio_dac_cdc_upsample.sv` -> `i2s_tx.sv`)
has not been investigated. Candidate angle: `capture_left.wav` starts with
~1600 samples of exact silence (`0x000000`) before a large startup
transient (see the companion recording-path finding below) and is by far
the largest file played this session (720000 frames vs. 72000 for the
tone) -- worth checking whether the underflow is a one-time priming/CDC-fill
race near the start (first `frame_tick` arriving before the FIFO has
enough margin) that a short/quiet-leading file is more likely to hit, or
whether it's sustained/content-independent and the tone file simply got
lucky. Re-running `capture_left.wav` a few more times to check for
consistency, and bisecting by truncating the file, would be reasonable
next steps.

**Companion finding (recording path, not yet fully explained either)**:
`record`-captured audio on this session (both channels, twice) showed the
same shape both times: a huge transient spike (~±225000-460000 out of
8388608 full scale) in the first ~0.1s, then a DC offset decaying
exponentially over ~12s (-56000 -> -18000 -> -3000 -> -100 -> ~0), settling
into a flat ~±1100-1200 noise floor with no further structure for the
remaining ~18s. Both channels (independent ADC inputs) tracked each other
almost exactly in both the transient and the settled noise floor. This
reads like a DC-servo/high-pass filter settling transient at
`RECORD_ENABLE` assert time, not real acoustic content -- consistent with
either no live mic signal being present during the test recordings, or a
record-path initialization behavior worth understanding on its own. Not
yet distinguished from each other; needs the section-3-style tap test
(watch `adc_peak_q23` respond specifically to a mic tap) with a human at
the board, which wasn't done this session.

Local files from this session (not committed): `wav/board_captures/
mic_30s_{left,right}.wav` (the 30s `capture_left`/`capture_right`
recording referenced above).
