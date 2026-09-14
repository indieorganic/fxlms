# KR260 AXI4-Lite Control Interface (kr260_axil)

## 1. Purpose

`kr260_fxlms` (see `kr260_fxlms_live_anc_port.md`) controls the FxLMS core
through `axi_bram_ctrl` + `blk_mem_gen` BRAM pairs, round-robin scanned by
`kr260_fxlms_regs_bridge.sv`. That design works for control writes, but its
status-readback direction is unreliable on real hardware: a hardcoded
constant word (`VERSION`) reads back wrong most of the time under a tight
polling loop, and different status words sometimes return each other's
exact values -- most likely because a free-running BRAM writer visiting
every address every cycle can lock into a stable, aliased collision phase
against a periodic PS-side reader on a true dual-port BRAM. A first fix
attempt (slowing the writer with a prescaler) made no measurable
difference.

`kr260_axil` is a new, third Vivado project that replaces that whole
architecture with a real AXI4-Lite register slave -- no BRAM, no
background scanning process of any kind, so the class of bug motivating
this redesign structurally cannot occur. It is modeled on
`/data/m55/fpga_min/fpga/m55_2G`'s `zu15_ps` block design and
`control_s_axi` register module, a real, silicon-validated pattern from an
unrelated project, rather than either of this project's own two prior
control-interface attempts (the BRAM design above, and the
`kr260_audio_ctrl_regs.sv` hand-written AXI4-Lite slave that hard-hung the
board on every access in the WAV redesign, root cause never found).

Two things distinguish this attempt from that earlier hang: it goes
through `M_AXI_HPM0_LPD` (the PS's Low Power Domain master,
`PSU__USE__M_AXI_GP2`) -- a PS master port never used for a custom
register slave in this project before -- and it reuses the reference's
`axi_interconnect` + advanced-options clock-split architecture (S00 on the
PS's own `pl_clk0`, M00 on a separately named, genuinely distinct BD-level
net) rather than a bare, directly-wired custom AXI4-Lite slave. Per
project decision, the M00 side is fed `pl_clk` at the RTL top level for
now (same physical net as S00 in this design), keeping the async-capable
interconnect architecture in place without adding a new MMCM -- a
genuinely different register clock stays a one-line top-level rewire if
ever needed.

Work proceeds in three verified stages: **Stage A** (this document's
current content) is PS + AXI-Lite bring-up only, no FxLMS core, no DMA --
proving the new PS master port + interconnect + register-slave combo is
reliable on real hardware before building anything on top, via the exact
same tight-polling stress test that caught the BRAM design's bug. Stage B
ports the FxLMS core onto this register interface; Stage C ports
`kr260_audio`'s WAV playback/record DMA into the same project. See the
plan record for the full three-stage breakdown.

## 2. Reference design: `/data/m55/fpga_min/fpga/m55_2G`

- **PS config**: `CONFIG.PSU__USE__M_AXI_GP2 {1}` (+
  `CONFIG.PSU__MAXIGP2__DATA_WIDTH {32}`) enables `M_AXI_HPM0_LPD`. Its
  `maxihpm0_lpd_aclk` pin has no fixed clock -- a bare input that must be
  externally driven; both this design and the reference tie it to
  `pl_clk0` (~99.999 MHz).
- **Interconnect + clock split**: one `axi_interconnect:2.1`,
  `ENABLE_ADVANCED_OPTIONS {1}`, `NUM_MI {1}`. `S00_AXI` <-
  `M_AXI_HPM0_LPD`, `S00_ACLK`/`ACLK` <- `pl_clk0`. `M00_AXI` exported as a
  flat AXI4-Lite BD port (`M_AXI`, `CONFIG.PROTOCOL {AXI4LITE}`); `M00_ACLK`
  /`M00_ARESETN` <- separately named external BD ports (`M00_ACLK_0`/
  `M00_ARESETN_0`). Because these look like different clock nets to the BD
  (even though the top level ties them to the same physical `pl_clk` in
  this design), Vivado auto-inserts an `axi_clock_converter`
  (`ACLK_ASYNC=1`) and an `axi_protocol_converter` (AXI4->AXI4-Lite) as
  internal `s00_couplers/auto_cc`/`auto_pc` sub-cells -- confirmed present
  in the generated BD (`kria_axil_kit_axi_interconnect_lpd_imp_auto_cc_0`/
  `..._auto_pc_0`).
- **`control_s_axi`** (`/data/m55/fpga_min/rtl/control_s_axi.sv`): a
  Vitis-HLS-generated AXI4-Lite slave. Its `WRIDLE -> WRDATA -> WRRESP`
  write FSM and `RDIDLE -> RDDATA` read FSM (simple, correct, one cycle per
  handshake phase) were kept in `kr260_axil_regs.sv`. Its internal address
  decode is hardcoded to 6 bits regardless of the declared
  `C_S_AXI_ADDR_WIDTH` -- `kr260_axil_regs.sv` widens this to 8 bits to fit
  the real register count. Its `A`/`B` "registers" are actually read-only
  passthroughs with the AXI-write path commented out, and only
  `WSTRB[0]` gates writes (no per-byte merge) -- neither convention was
  carried over as-is; `kr260_axil_regs.sv`'s registers are genuine
  read/write words gated the same way (fine, since every register here is
  a full 32-bit word, matching the BRAM design's own convention).

## 3. `kr260_axil_regs.sv` register map

Same field semantics as `kr260_fxlms_regs_bridge.sv` (so Stage B's port is
mechanical), laid out as two separate byte ranges rather than aliased on
one shared word space, since real AXI4-Lite gives independent read/write
address decode per transaction:

CTRL (PS write), byte offsets `0x00`-`0x3C`: `SCRATCH, DMA_RESET,
AUDIO_ENABLE, AUDIO_CTRL, OUTPUT_GAIN, OUTPUT_CTRL, LIMITER_THRESHOLD,
ID_ENABLE, WATCHDOG_CYCLES, HEARTBEAT_COMMIT, COEF_ADDR, COEF_DATA,
COEF_COMMIT, SHAT_READ_ADDR, RECORD_SOURCE_RAW, STATUS_CLEAR_COMMIT`.

STATUS (PS read), byte offsets `0x40`-`0x60`: `VERSION` ("FXL1" =
`0x4658_4C31`, deliberately distinct from the BRAM design's "FXK1", so the
two designs are never confusable on a scope/UIO dump), `AUDIO_STATUS,
ID_COMPLETED, LIVE_FAULTS, ADC_PEAK, DAC_PEAK, SHAT_READ_DATA,
CAPTURE_DROP_COUNT, SCRATCH_ECHO`.

**Real, mechanical improvement over the BRAM design**: a genuine AXI4-Lite
write-handshake completing on a specific address (`w_hs && waddr==ADDR`)
is a real, one-shot "a write just happened" pulse. The doorbell/pulse
actions (`HEARTBEAT_COMMIT`, `COEF_COMMIT`, `COEF_ADDR` reload,
`STATUS_CLEAR_COMMIT`) fire on *every* write to their address, including a
repeated identical value -- eliminating the BRAM design's "software must
write a fresh, distinct value or the doorbell silently doesn't fire"
caveat entirely. Verified directly in `tb_kr260_axil_regs.sv`'s "repeat
value STILL pulses" checks.

## 4. Unit verification

`tb_kr260_axil_regs.sv` drives real AXI4-Lite write/read transactions
(a small BFM with independent per-channel handshake-completion tracking,
deliberately avoiding any dependence on simulator-specific same-edge
event-region ordering) against `kr260_axil_regs.sv` directly -- no
behavioral BRAM model needed at all, since there's no BRAM in this design.
Covers: reset values, plain scalar passthrough, the `VERSION` word,
`AUDIO_STATUS` sticky-fault set/clear, heartbeat doorbell firing on every
write (including repeats), the `ID_ENABLE` busy-gate, coefficient
commit+auto-increment (also firing on a repeated commit value, unlike the
BRAM design), `shat` readback passthrough, and the `SCRATCH`/
`SCRATCH_ECHO` round trip. First run: `KR260_AXIL_REGS_PASS`, zero errors.

Run via (Xcelium 2403, license env from `~/xc2403.env`):
```
export LM_LICENSE_FILE=/data/tools/Cadence/license.dat:27000@prime
xrun -64bit -sv -top tb_kr260_axil_regs \
  rtl/kr260_axil_regs.sv tb/tb_kr260_axil_regs.sv -l results/kr260_axil_regs.log
```

## 5. Toolchain / build pipeline (Stage A)

- `kria_base_v4.tcl` creates the `kr260_axil` Vivado project (part
  `xck26-sfvc784-2LV-c`, design name `kria_axil_kit`).
- `extend_bd_axil.tcl` builds the BD: PS with `M_AXI_HPM0_LPD` enabled,
  one `axi_interconnect` (`ENABLE_ADVANCED_OPTIONS`, clock split), and a
  `proc_sys_reset` for the PS-side clock domain. (First written with an
  externalized `M_AXI` port for `kr260_axil_regs.sv` to live outside the
  BD as plain RTL -- superseded by section 6's finding.)
- `package_axil_regs.tcl` packages `kr260_axil_regs.sv` as a real Vivado
  IP-XACT component (`user.org:user:kr260_axil_regs:1.0`,
  `ip_repo/kr260_axil_regs/`).
- `integrate_axil_regs.tcl` removes the externalized `M_AXI` port and
  instantiates the packaged IP directly inside the BD instead, wired to
  `axi_interconnect_lpd/M00_AXI`; ties its FxLMS-specific status inputs to
  fixed test values via `xlconstant` cells (Stage A has no core attached
  yet); assigns its address window (`0x8000_0000`-`0x8000_0FFF`, 4 KiB).
- `add_sources_axil.tcl` adds `kr260_axil_top.sv` (now just the thin BD
  wrapper instantiation, section 6), sets it as top.
- `kr260_axil.xdc`: just `fan_en_b` and `BITSTREAM.GENERAL.COMPRESS` --
  Stage A has no other board I/O (no I2S, no external oscillator; `pl_clk`
  comes entirely from the PS).
- `build_axil.tcl`: synth + impl + bitstream + XSA export
  (`kr260_axil_top.xsa`).
- `dts_gen_axil/gen_dt.tcl`: exports the XSA and runs DTG to produce
  `pl.dtsi` (see section 6 for why this needed the IP-packaging fix
  first), hand-edited to override `kr260_axil_regs_0`'s `compatible`
  string to `"generic-uio"`, compiled with `dtc -@ -O dtb -i <bsp_dir>
  pl.dtsi -o pl.dtbo`.
- `app_axil/{kr260_axil_top.bit.bin, kr260_axil_top.dtbo, shell.json}` is
  the `xmutil loadapp`/`unloadapp` app bundle, installed under
  `/lib/firmware/xilinx/kr260_axil/` on the board.
- Bring-up tool: `sw/kr260_axil_tool.c` (`status`, `selftest`,
  `version-loop [n]` -- the last one is the exact diagnostic that caught
  the BRAM design's bug, reused here as the hardware verification gate).

## 6. A real gap found during bring-up: DTG can't see plain external-port RTL

Stage A's first working build (PS + interconnect + `kr260_axil_top.sv`
instantiating `kr260_axil_regs.sv` as plain top-level RTL, connected via an
externalized `M_AXI` BD port) synthesized and implemented cleanly, but the
device-tree generator produced **no `pl.dtsi` at all** --
`WARNING: dt_zocl enabled and No PL ip's found in specified design, skip
adding zocl node`. Xilinx's DTG/zocl flow only creates a node for a
recognized BD peripheral with a real IP-XACT identity and address map;
a plain external BD port with an address segment assigned to it (no actual
cataloged IP behind it) is invisible to it entirely -- and since nothing
else in this minimal BD (just PS + `axi_interconnect` + `proc_sys_reset`)
looked like a "PL IP" either, the *entire* overlay was skipped, not just
the one node (missing even the essential `fpga_full` firmware-loading
fragment that `xmutil loadapp` depends on).

Fix: package `kr260_axil_regs.sv` as a real Vivado IP-XACT component
(`package_axil_regs.tcl`, `user.org:user:kr260_axil_regs:1.0`) and
instantiate it *inside* the BD, connected directly to
`axi_interconnect_lpd/M00_AXI` (`integrate_axil_regs.tcl`), rather than
exporting the AXI4-Lite bus out to plain top-level RTL. This matches how
every other custom peripheral in this project that needed UIO exposure
(`axi_gpio`, `axi_dma`, `axi_bram_ctrl`) was always a real packaged/
cataloged BD cell -- the m55_2G reference's own `control_s_axi` being
plain external RTL evidently works for that project because it doesn't
rely on this same DTG/zocl/`xmutil loadapp` pipeline at all.

Packaging notes: `ipx::package_project`'s own auto-inference correctly
recognized the bare (non-`s_axi_`-prefixed) AXI4-Lite port names without
needing an explicit `ipx::infer_bus_interface` call. It also
false-positived on the plain data output `dma_sw_reset` (matched a
reset-signal naming heuristic purely from the substring "reset") as a
second, bogus reset-type bus interface -- removed with
`ipx::remove_bus_interface`. Once packaged, `kr260_axil_top.sv` shrank to
just the BD wrapper instantiation (no more raw AXI4-Lite signal plumbing
at the top level); the FxLMS-specific status inputs are tied to fixed test
values via `xlconstant` cells inside the BD instead.

The resulting `pl.dtsi` correctly includes both the `fpga_full` fragment
and a `kr260_axil_regs@80000000` node, overridden to `compatible =
"generic-uio"` per this project's established pattern (one cosmetic-only
DTG quirk: it couldn't trace `ACLK`'s clock source through the external
`M00_ACLK_0` port's top-level self-loop back to `pl_clk`, so it emitted a
synthetic `misc_clk_0` "fixed-factor-clock" alias instead of referencing
`clocking0` directly -- irrelevant once the node's `compatible` string is
overridden and its clock/clock-names properties are stripped anyway).

## 7. Hardware verification (Stage A gate) -- PASSED

Board `192.168.2.226`, app `kr260_axil` loaded via `xmutil loadapp`. UIO
device enumerates as `/dev/uio5` at `0x80000000`/4KiB, matching
`kr260_axil_tool.c`'s default with no adjustment needed.

- `status`: correct on the very first read after load (`version=
  0x46584c31`, no startup race, unlike the BRAM design's first-read
  transient before its clock wizard locked).
- `selftest`: `SELFTEST_PASS` -- `SCRATCH`/`SCRATCH_ECHO` round trip and
  five distinct-value iterations all correct, `VERSION` correct.
- `version-loop 5000`: **`bad=0`** -- vs. the BRAM design's ~80-90% failure
  rate on the exact same test shape (a hardcoded constant word read in a
  tight polling loop).
- `version-loop 200000`: **`bad=0`** -- a 40x larger run, still zero
  failures, confirming this isn't a smaller-sample-size fluke.

Stage A is confirmed solid. Proceeding to Stage B (port the FxLMS core
onto this register interface) is unblocked.

## 8. Stage B: full FxLMS core + live audio datapath -- PASSED

Ported the complete `kr260_fxlms_top.sv` datapath onto the Stage A
control interface, replacing `kr260_fxlms` entirely: `fxlms_pkg.sv`,
`anc_fxlms_24k_bram.sv`, `nlms_gain_div_q23.sv`, `udiv64_seq.sv`,
`fxlms_core_arbiter.sv`, `fxlms_live_stream.sv`, `audio_output_stage.sv`,
`audio_fault_monitor.sv`, `peak_meter.sv`, `audio_clk_gen.sv`,
`audio_cdc_fifo.sv`, `audio_dac_cdc_upsample.sv`, `i2s_rx.sv`, `i2s_tx.sv`,
`dma_reset_ctrl.sv`, and `clk_wiz_audio` all reused verbatim from
`kr260_fxlms` -- unchanged RTL, unchanged wiring, only the control-
interface instantiation differs. `kr260_axil_regs_0`'s remaining ~25
control/status ports (previously tied to Stage A test constants) were
exposed as flat BD pins (`expose_axil_regs_ports.tcl`) and wired directly
in `kr260_axil_top.sv`, exactly like `kr260_fxlms_top.sv` wired the
equivalent `kr260_fxlms_regs_bridge.sv` ports (one fix needed along the
way: `make_bd_pins_external` silently no-op'd on input pins that had just
had their driving `xlconstant` deleted, leaving a stale driverless net
behind -- fixed by explicitly deleting that net first).

Build result: 4,737 CLB LUTs (4.04%), 4x RAMB36E2 + 3x RAMB18E2 -- same
BRAM inference as the working `kr260_fxlms` core (no regression from
porting the same `anc_fxlms_24k_bram.sv` file onto a different top level).

Hardware verification, board `192.168.2.226`, `/dev/uio5`:
- `status`/`selftest`: pass, same as Stage A.
- `version-loop 50000`: **`bad=0`** -- still flawless with the full core
  and live audio front-end attached and running.
- `clock-check`: audio clock locked.
- `monitor -t 5` (`AUDIO_ENABLE=1`, output still muted): **stable,
  correct status on every one of 5 polls** -- `version` correct every
  time, `audio_clk_locked=1`, no FIFO faults, and a real, consistent
  `adc_peak_q23=169089` reading (genuine ambient signal on the ADC,
  unchanging across polls as expected for steady ambient noise) with
  `dac_peak_q23=0` (correctly silent while muted). This is the strongest
  evidence yet that the whole ported datapath -- I2S RX, live core,
  peak meters, status readback -- is functioning correctly end-to-end on
  real hardware, not just the register interface in isolation.

**Not yet run**: live (unmuted) ANC audio -- `kr260_axil_tool live` is
implemented and staged, deliberately not run yet pending the same
gain/volume decision as `kr260_fxlms_tool live` faced (no live audio has
been played through this specific board/DAC path from this design, and
the physical setup's feedback risk hasn't been characterized).

`kr260_axil` now supersedes `kr260_fxlms` for live ANC. `kr260_audio`
(separate project, WAV playback/record via `axi_dma`) is untouched and
still independently loadable.

## 9. Live loopback path

A real-time, direct ADC->DAC passthrough mode, bypassing the FxLMS core
entirely -- reusing zu15mini's original `LOOPBACK_CTRL` concept
(`axi_control_regs.sv`: enable + error/ref channel select) but
implemented as a simple mux ahead of `audio_output_stage` in
`kr260_axil_top.sv`, rather than zu15mini's separate standalone 44.1kHz
`i2s2_axis_engine` path -- reuses the already-verified `i2s_rx`/
`audio_output_stage`/`i2s_tx` chain directly (same clock domain as
`y_out_audio`, so the mux itself needs no CDC; only the two control bits
do, via the same 2-flop sync already used for gain/mute/limiter).

New `kr260_axil_regs.sv` register: `CW_LOOPBACK_CTRL` (byte `0x64`, bit0
enable, bit1 error/ref channel select), plain read/write scalar, no
doorbell needed. New `kr260_axil_tool` command: `loopback -t seconds [-E]
[-g gain-q23] [-l limiter-q23] [-R ramp-step]` (`-E` selects the
error-mic channel instead of reference-mic).

Adding two ports to an already-packaged BD IP required `upgrade_ip` on
the stale cell after re-running `package_axil_regs.tcl` (`add_loopback_
ports.tcl`) -- worked cleanly on the first try, no BD rework needed
beyond that.

Build impact: +50 LUTs (4,787 total, 4.09%) for the mux and sync flops.

**Hardware verification**: `version-loop`/`selftest` still pass after the
change. `loopback -t 5` at unity gain: **`adc_peak_q23` exactly equalled
`dac_peak_q23` on every single status poll** (a bit-exact passthrough
confirmation), audio clock stayed locked, no live faults, confirmed
audible by ear. A follow-up `loopback -t 30` run showed peak levels
climbing steadily throughout the run (382,566 -> 4,450,156, ~53% of full
scale by the end) while `adc_peak_q23`/`dac_peak_q23` continued to match
each other exactly at every step -- the signature of real acoustic
feedback building up (mic picking up the speaker's own output), not a
data-path fault. Expected and inherent to this mode: unlike FxLMS ANC,
raw loopback has no anti-feedback processing at all. **Caution**: avoid
long unity-gain loopback runs with the mic and speaker in close proximity
(the normal ANC setup); prefer short runs or reduced gain (`-g`) if
testing for more than a few seconds.
