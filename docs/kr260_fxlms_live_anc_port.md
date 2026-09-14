# KR260 Live FxLMS ANC Port

## 1. Purpose

This document records porting the full fixed-point FxLMS active noise
cancellation core from `rtl/anc_fxlms_24k_bram.sv` (the zu15mini project)
to KR260, so KR260 can act as a live ANC platform in its own right rather
than only a WAV playback/record board (`kr260_audio_uio_redesign.md`).
Motivation: KR260's Pmod-I2S2 connection was already proven solid by that
earlier work (playback, record, and a clean electrical DAC-to-ADC
loopback all verified with no distortion), so it is a good host for the
real algorithm, not just a test rig for the audio datapath.

Result: the core synthesizes and fits comfortably (section 4), the design
builds, deploys, and boots on real hardware with no crashes, and the
control-write path is confirmed working. Live audio has not yet been
run, and a status-readback bug is still open (section 6) -- see section 7
for exact current status.

## 2. Scope: live ANC only, Phase 3/4 dropped

zu15mini's `fpga_top.sv` juggles four mutually-exclusive `mode`s behind
one shared `fxlms_core_arbiter`: Phase 3 replay, Phase 4 digital closed
loop, Phase 5 live I2S, and a WAV playback/loopback mode. The core itself
(`anc_fxlms_24k_bram.sv`) has zero dependency on the Phase 3/4 wrapper
files. This port keeps only the Phase 5 live-I2S path:

- Phase 3 (replay-via-shared-core) and WAV-mode playback are already
  covered, independently and more simply, by `kr260_audio_tool` (UIO/DMA,
  no core involvement at all).
- Phase 4 (digital closed loop) and Phase 3 replay were verification aids
  to build confidence in the shared core before connecting real hardware.
  That confidence already exists from zu15mini's own test campaign (same,
  unmodified core RTL); KR260's actual value-add is the live I2S path.

`fxlms_core_arbiter.sv` was kept byte-for-byte identical to zu15mini's
original (an initial attempt to trim its `p3_*`/`p4_*` ports broke
compatibility with zu15mini's own `tb_phase5_serial.sv`, which instantiates
it with the full port list). `kr260_fxlms_top.sv` just ties `mode=2'd2`
and all `p3_*`/`p4_*` inputs to the same constants the testbench itself
uses, rather than modifying the arbiter.

Files reused verbatim from `/data/fxlms/rtl/` (confirmed byte-identical
via `diff`): `fxlms_pkg.sv`, `anc_fxlms_24k_bram.sv` (before the BRAM
rewrite in section 4), `nlms_gain_div_q23.sv`, `udiv64_seq.sv`,
`fxlms_core_arbiter.sv`, `fxlms_live_stream.sv`, `audio_output_stage.sv`,
`audio_fault_monitor.sv`, `peak_meter.sv`. RTL already present in
`kr260_dma/fpga/rtl/` from the WAV redesign, reused as-is: `i2s_rx.sv`,
`i2s_tx.sv`, `audio_dac_cdc_upsample.sv`, `audio_cdc_fifo.sv`,
`dma_reset_ctrl.sv`, `clk_wiz_audio`.

New RTL: `kr260_fxlms_top.sv` (the integration, modeled on zu15mini's
`fpga_top.sv` with the Phase 3/4/WAV-mode branches removed) and
`kr260_fxlms_regs_bridge.sv` (section 3).

Milestone 1 (this pass): bare live ANC, no DMA -- I2S ADC -> FxLMS live
core -> I2S DAC, controlled entirely through the BRAM register interface.
`fxlms_live_stream`'s optional diagnostic recording tap exists in the RTL
(`m_tready` tied high, so it never backpressures) but is not wired to any
DMA channel yet. Milestone 2 (a single S2MM-only `axi_dma` channel for
that tap) is deferred until Milestone 1 is solid on real hardware.

## 3. Control/coefficient interface: `axi_bram_ctrl` + BRAM, not AXI4-Lite

zu15mini's own control/coefficient register bank
(`axi_control_regs.sv`) is a hand-written AXI4-Lite slave -- the same
architectural pattern as `kr260_audio_ctrl_regs.sv`, which hard-hung the
board on every single access during the WAV redesign
(`kr260_audio_uio_redesign.md`, section 4), just much larger (48+
registers, two-phase AW/W handshake, combinational read mux). Reusing it
as-is would risk repeating that failure in a higher-stakes system, and a
plain `axi_gpio` (4-bit out / 8-bit in) is nowhere near enough capacity
for FxLMS's real control surface (mode, coefficient load/readback,
watchdog, gain/limiter, sticky faults, peak meters).

Chosen design instead: two `blk_mem_gen` True Dual Port BRAMs, each
fronted by a Xilinx `axi_bram_ctrl` on the PS side (`M_AXI_HPM0_FPD`,
`SINGLE_PORT_BRAM=0`, `DATA_WIDTH=32`) -- the same trust tier as the
`axi_gpio` swap that fixed the earlier hang, just with real register/
coefficient capacity. Both BRAMs' native Port B goes to
`kr260_fxlms_regs_bridge.sv`, a plain synchronous-read/write module with
no AXI4-Lite protocol logic of any kind. `blk_mem_gen` exposes a full
32-bit **byte** address on the native port when paired with
`axi_bram_ctrl` (matching AXI4 byte-addressing), regardless of the actual
512-word depth configured -- confirmed against the real IP configuration
during BD bring-up.

**CTRL_BRAM** (PS write, bridge read): PS writes config words via its own
`axi_bram_ctrl` port; the bridge continuously round-robin reads every
word on the native port, one word per cycle, shadowing each into its own
register (`CW_SCRATCH=0, CW_DMA_RESET=1, CW_AUDIO_ENABLE=2,
CW_AUDIO_CTRL=3, CW_OUTPUT_GAIN=4, CW_OUTPUT_CTRL=5,
CW_LIMITER_THRESHOLD=6, CW_ID_ENABLE=7, CW_WATCHDOG_CYCLES=8,
CW_HEARTBEAT_COMMIT=9, CW_COEF_ADDR=10, CW_COEF_DATA=11,
CW_COEF_COMMIT=12, CW_SHAT_READ_ADDR=13, CW_RECORD_SOURCE_RAW=14,
CW_STATUS_CLEAR_COMMIT=15`).

**STATUS_BRAM** (bridge write, PS read): the bridge continuously writes
every status word, round-robin, from live core/fault signals
(`SW_VERSION=0` ("FXK1"=`0x46584B31`), `SW_AUDIO_STATUS=1,
SW_ID_COMPLETED=2, SW_LIVE_FAULTS=3, SW_ADC_PEAK=4, SW_DAC_PEAK=5,
SW_SHAT_READ_DATA=6, SW_CAPTURE_DROP_COUNT=7, SW_SCRATCH_ECHO=8`); PS
reads it back via its own `axi_bram_ctrl` port. See section 6 for a real
reliability bug found in this direction.

**Doorbell convention**: a plain memory word has no native "a write just
happened" pulse (unlike AXI4-Lite's `wvalid`/`wready`), so pulse-type
actions (`HEARTBEAT_COMMIT`, `COEF_ADDR` reload, `COEF_COMMIT`,
`STATUS_CLEAR_COMMIT`) are detected by comparing each word against its
own last-seen value every scan pass. **Caveat**: writing the same value
twice in a row to one of these words is silently not a new event --
software must always write a fresh, distinct value (e.g. a free-running
counter), which `kr260_fxlms_tool.c`'s `g_doorbell` counter does.
Coefficient load auto-increments an internal address counter after each
`COEF_COMMIT`, reloaded only on a genuine `COEF_ADDR` value-change (not
on every routine re-scan).

Sticky FIFO fault bits are cleared only via `STATUS_CLEAR_COMMIT`.
`kr260_fxlms_tool.c`'s `safe_init()` writes known-safe defaults (mute=1,
audio_enable=0, id_enable=0, gain=0, limiter=max) as the first action on
every invocation, since CTRL_BRAM is real memory with no hardware-
guaranteed reset value, unlike an AXI4-Lite register with defined
power-up state.

## 4. The BRAM-inference crisis and its fix

`anc_fxlms_24k_bram.sv` was originally written assuming free, zero-
latency combinational reads on five internal arrays (`u_hist[750]`,
`shat[750]`, `x_hist[1050]`, `xf_hist[1050]`, `w_ctrl[1050]`) -- fine for
zu15mini's own ASIC-scale target, but the unmodified core failed to
synthesize within budget on KR260's xck26 fabric (117,120 LUTs
available):

1. **163,403 LUTs (39% over budget), 0 BRAM used.** Root cause:
   single-cycle full-array `for`-loop resets on all five arrays,
   discouraging BRAM inference entirely. Fix: changed the reset to a
   one-address-per-cycle walking clear (new FSM states `CLR_ALL`/
   `CLR_ID`/`CLR_ANC`), so no process resets an entire array in one cycle.
2. **235,193 LUTs (worse than before), 0 BRAM used.** Vivado's synth log
   named the reasons directly: "RAM is sensitive to asynchronous reset
   signal" and "RAM has multiple writes via different ports in same
   process," for every one of the five arrays. Fix: consolidated each
   array's writes into dedicated, reset-free `always_ff` processes, one
   per BRAM port.
3. **235,193-235,964 LUTs, 0-4 unrelated BRAM tiles**, with *both*
   `ram_style="block"` and `ram_style="distributed"`. Isolated via eight
   small standalone synthesis experiments
   (`ram_test.sv` .. `ram_test8.sv`, seconds per run vs. minutes for a
   full project build) down to the real, structural cause: **a same-cycle
   combinational read (address computed and used in the same cycle) can
   never map to a real Block RAM primitive** -- a physical BRAM's read
   port is inherently registered in hardware, no RTL restructuring can
   avoid that, only a genuine added pipeline cycle can. Distributed RAM
   (LUTRAM) can do a zero-latency read, but cannot support two
   simultaneous write ports in one cycle (`w_ctrl` needs true dual-write,
   confirmed as a real hardware limit via the same isolated tests) -- only
   real Block RAM's dual-port mode can.

**The fix**: a full pipeline re-derivation adding one registered-read
cycle per array access, using the canonical UG901 dual-port template per
port (`ram_test8.sv`, confirmed mapping to real `RAMB18E2`/`RAMB36E2`):

```systemverilog
always_ff @(posedge clk) begin
  if (we) begin mem[addr] <= din; dout <= din; end
  else    dout <= mem[addr];
end
```

Applied as 8 BRAM ports across the five arrays (some needing two ports,
one read-write + one read-only; `w_ctrl` needing two full read-write
ports since the controller update genuinely writes two adjacent taps per
step). All 4 major dot-product/update state-machine loops
(`ID_DOT`/`ANC_DOT`/`ID_UPDATE`/`ANC_UPDATE`) were re-timed for the added
latency: accumulate-gate shifted from `idx>=1` to `idx>=2`, loop
termination shifted by one, and the 3-stage update sub-sequencer widened
to 4 stages so the final write-back uses the now-valid registered
`dout` instead of a same-cycle read.

Two real logic bugs were found and fixed during this rewrite:
`mod_addr(...)[PAW-1:0]` (a part-select directly on a function call's
return value) synthesizes fine under Xcelium but is rejected by Vivado's
synthesizer ("syntax error near '['") -- fixed via an intermediate
`integer` variable at both occurrences; and a genuine multi-driver bug
where `id_dot_tap` was computed in both the sequential FSM and the new
`always_comb` read-address mux, leaving it effectively undefined
(`zhat`/`acc` read as X in simulation) -- fixed by computing it in exactly
one place.

**Result** (standalone `anc_fxlms_24k_bram` synthesis,
`xck26-sfvc784-2LV-c`): **2,842 LUTs (2.43%)**, `LUT as Memory: 624`
(small port-infrastructure LUTRAM), 4x `RAMB36E2` + 3x `RAMB18E2` real
Block RAM, `w_ctrl_reg` explicitly logged as "recognized as a true dual
port RAM template." Full project (`kr260_fxlms_top`, everything included):
**3,973 CLB LUTs (3.39%)**, 9.5 Block RAM tiles used post-implementation
(6.60%) -- comfortably within budget.

A second, unrelated tooling trap was found while chasing this down: after
the RTL fix was already correct and independently verified in isolated
synthesis, a full project rebuild still reproduced the *exact* old
163,403/235,193-LUT failure. Root cause: Vivado's
`AUTO_INCREMENTAL_CHECKPOINT` feature was silently reusing a stale,
pre-fix reference checkpoint (`Reuse %: 82.7`, visible in the run's own
`runme.log`), carrying forward the old failed RAM-to-register fallback
netlist. `reset_run` does not clear this. Fix (`disable_incr_synth.tcl`):
`set_property AUTO_INCREMENTAL_CHECKPOINT 0 [get_runs synth_1]`,
`set_property INCREMENTAL_CHECKPOINT {} [get_runs synth_1]`, plus manual
deletion of the stale `.dcp` file
(`kr260_fxlms.srcs/utils_1/imports/synth_1/kr260_fxlms_top.dcp`).

Re-timing the pipeline also meant zu15mini's own testbenches needed minor,
narrowly-scoped adjustments (not a design change, just accounting for the
now-correct added latency): `tb_phase5_id.sv` waits for the core's
post-reset walking clear to finish before its first tick, and its
per-sample deadline moved from 3333 to 8000 cycles (a generous
hang-detection bound, not a real-time requirement). `tb_phase5_serial.sv`
needed a more interesting fix: its simulated clock was 80 MHz (zu15mini's
target), but KR260's real `pl_clk` runs at ~99.999 MHz. Since audio
sample rate (~24 kHz) is identical on both platforms, KR260's real
per-frame budget is ~4167 cycles vs. zu15mini's ~3333 -- a design that is
"too slow" at 80 MHz can be comfortably real-time-feasible at KR260's
faster clock. Measured: **3,822 cycles/sample**, exceeding the simulated
3333-cycle budget (causing the testbench's shallow `audio_cdc_fifo` to
overflow) but fitting KR260's real ~4167-cycle budget with ~8% margin.
Fixed by changing the testbench's simulated clock period to KR260's real
rate (`#5.00005`, from `#6.25`) and raising its deadline to 4500.

## 5. Toolchain / build pipeline

- `kria_base_v3.tcl` creates the `kr260_fxlms` Vivado project (part
  `xck26-sfvc784-2LV-c`), copying `kria_base_v2.tcl`'s pattern.
- `extend_bd_fxlms.tcl` builds the block design: `blk_mem_ctrl`/
  `blk_mem_status` (True Dual Port RAM, 512x32) each paired with
  `axi_bram_ctrl_ctrl`/`axi_bram_ctrl_status`, both on `M_AXI_HPM0_FPD`
  (reused from the WAV redesign specifically to avoid the spurious
  `clocking1`/PL1 device-tree node that `M_AXI_HPM1_FPD` generates). Three
  follow-up fix scripts corrected real BD bugs found during bring-up:
  `fix_bram_addr_ctrl.tcl`/`fix_bram_addr_status.tcl` (stale/duplicate
  address segments, the same class of bug as the WAV redesign's own
  address-segment fix), `fix_web_width.tcl` (`web` forced to 4 bits by BD
  automation even though `Use_Byte_Write_Enable=false` was requested),
  `fix_enb.tcl` (`enb` on both BRAMs found disconnected after a
  `validate_bd_design` pass silently dropped it).
- `create_clk_wiz_fxlms.tcl` creates `clk_wiz_audio`, reused unmodified
  from the WAV redesign.
- `add_sources_fxlms.tcl` adds the RTL and sets `kr260_fxlms_top` as top.
- `kr260_fxlms.xdc` is byte-identical to `kr260_top_audio.xdc` (same
  PMOD1 wiring).
- `build_fxlms.tcl` runs synth + impl + bitstream + XSA export
  (`write_hw_platform -fixed -include_bit`).
- `disable_incr_synth.tcl` must be run once per project before a rebuild
  that follows an RTL fix to a previously-failed synthesis (section 4).
- `dts_gen_fxlms/gen_dt.tcl` exports the XSA and runs DTG to produce
  `pl.dtsi`, hand-edited to override both `axi_bram_ctrl_ctrl` and
  `axi_bram_ctrl_status`'s `compatible` string to `"generic-uio"`
  (stripping their IP-specific properties, same pattern as the WAV
  redesign), then compiled with `dtc -@ -O dtb -i <bsp_dir> pl.dtsi -o
  pl.dtbo`.
- `app_fxlms/{kr260_fxlms_top.bit.bin, kr260_fxlms_top.dtbo, shell.json}`
  is the `xmutil loadapp`/`unloadapp` app bundle, installed under
  `/lib/firmware/xilinx/kr260_fxlms/` on the board.

## 6. Unit verification

Reused zu15mini's Phase 5 testbenches with the minimal timing adjustments
from section 4 (`tb_phase5_id.sv`, `tb_phase5_serial.sv`,
`tb_phase5_units.sv`) -- all pass, including the full 2048-sample
`tb_phase5_serial.sv` ANC run. New testbench for the one genuinely new
module: `tb_kr260_fxlms_regs_bridge.sv`, covering scalar passthrough, the
`VERSION` status word, sticky-fault set/clear, heartbeat doorbell (fires
once, not on a repeated value), `ID_ENABLE` busy-gate, coefficient
commit+auto-increment+no-double-fire-on-repeat, and `shat` readback
passthrough -- passed on first run.

## 7. Hardware verification and a real, still-open status-readback bug

Build fits comfortably (section 4's final numbers), XSA/device-tree/app
bundle assembled and deployed to board `192.168.2.226`.

**Working**: `xmutil loadapp kr260_fxlms` loads cleanly, no hangs, no
crashes. UIO devices enumerate as expected (`/dev/uio5` = CTRL_BRAM at
`0xA0010000`, `/dev/uio6` = STATUS_BRAM at `0xA0012000`, matching
`kr260_fxlms_tool.c`'s compiled-in defaults with no adjustment needed).
`clk_wiz_audio` locks. CTRL_BRAM (PS write / bridge read -- control,
gain, mute, coefficient load) reads back correctly every time tested; no
hangs at all, in contrast to the WAV redesign's custom-register history.

**Not working**: STATUS_BRAM readback (bridge write / PS read -- version,
clock-locked, faults, peak meters) is unreliable. `SW_VERSION`, a
hardcoded constant rewritten every scan pass without exception, reads
correctly only ~10-20% of the time in a tight polling loop; other status
words intermittently return *other* words' exact values (e.g.
`SW_LIVE_FAULTS` reading back exactly `SW_VERSION`'s constant,
`0x46584B31`), which points at some kind of address/data aliasing on the
BRAM round-robin write path rather than random bus noise. A first fix
attempt -- gating the round-robin scanner with a 512-cycle prescaler, on
the theory that a same-address BRAM read/write collision was aliasing
into a stable wrong value against a very regular software poll -- made no
measurable difference after a full rebuild/redeploy/retest cycle (still
~88% wrong in the same tight-loop test, down from ~99.9%, within the
noise of two separate runs). Root cause is **not yet found**; the leading
candidate explanation was not confirmed, so it should not be trusted.
Real hardware instrumentation (an ILA on the STATUS_BRAM native port and
`axi_bram_ctrl`'s AXI side) is the recommended next step over further
blind RTL changes, given each rebuild/redeploy/retest cycle costs
~10 minutes.

This bug does **not** block the audio datapath or the control-write path
-- `AUDIO_ENABLE`, gain, mute, and coefficient loading all go through
CTRL_BRAM, which is unaffected. It does mean `status`/`monitor`/
`clock-check`'s printed output cannot be trusted yet (`wait_clk_locked`'s
2-second polling window happens to succeed anyway, since it retries every
10ms and only needs one correct read out of ~200 tries).

**Live ANC audio has not yet been run** on real hardware as of this
writing -- staged and ready (`kr260_fxlms_tool live -t <seconds> -g
<gain-q23>`), deliberately held off pending a decision on gain/duration
for the first unmuted test, given no live audio has been played through
this design's DAC output yet and the physical setup (what's connected,
proximity to the mic) has not been characterized for feedback risk.

## 8. `kr260_fxlms_tool` usage

```
kr260_fxlms_tool clock-check
kr260_fxlms_tool status
kr260_fxlms_tool monitor -t seconds
kr260_fxlms_tool identify -t seconds [-o shat.hex]
kr260_fxlms_tool load-shat -s shat.hex
kr260_fxlms_tool live -t seconds [-g gain-q23] [-l limiter-q23] [-r ramp-step] [-s shat.hex]
```

Default UIO device paths (`-c`/`-u` override them): control `/dev/uio5`,
status `/dev/uio6`. `safe_init()` (mute=1, audio_enable=0, id_enable=0,
gain=0) runs as the first action of every command, since CTRL_BRAM has no
hardware-guaranteed reset value. `live`'s default gain is unity
(`1<<23`, full-scale, Q1.23) -- pass `-g` explicitly for a reduced-volume
first test.

## 9. Known limitations

- STATUS_BRAM readback bug (section 7) -- open, root cause not found.
- Live ANC not yet exercised on real hardware; no acoustic or electrical
  secondary-path measurement exists yet for KR260 (zu15mini's own
  18-19 dB tonal reduction is the eventual sanity bar once this is
  attempted).
- Milestone 2 (DMA-backed diagnostic recording tap via
  `fxlms_live_stream`'s `m_tdata` port) not started -- `m_tready` is tied
  high in `kr260_fxlms_top.sv` so the tap currently free-runs and is
  simply never consumed.
- `fxlms_core_arbiter.sv`'s untrimmed `p3_*`/`p4_*` ports are tied to
  constants in `kr260_fxlms_top.sv` rather than removed from the arbiter,
  to preserve compatibility with zu15mini's own testbenches (section 2).
