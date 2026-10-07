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

## 10. Phase 4: digital closed-loop ANC regression

zu15mini's "Phase 4" is a fully-digital closed-loop bit-exact acceptance
test: feed real recorded `x[n]`/`d[n]` disturbance data through the
shared FxLMS core, close the loop on-chip with a digital model of the
acoustic secondary path (`secondary_path_fir.sv`, computing a simulated
error-mic residual `e[n]` from the core's own `y[n]`), and compare the
resulting `y[n]`/`e[n]` against MATLAB reference vectors
(`matlab/matlab_out_bittrue_fixed_v2_24k/{x,d,s_true,y,e}_q23_int.txt`,
`shat_final_q23_hex.txt`; 48000 samples, 750 taps) for exact integer
equality. Unlike Phase 5, it needs no real-time delivery -- only
software-paced, one sample at a time.

**Design**: `mode` (`CW_MODE`, byte `0x68`, reset default `2'd2` so
existing live-ANC/loopback behavior is unaffected unless software opts
in) selects which of Phase 4 / Phase 5 drives the shared
`anc_fxlms_24k_bram.sv` core via `fxlms_core_arbiter.sv` (already carried
the full `p3_*/p4_*/p5_*` port list and the `err_valid`/`ANC_ERR_WAIT`
handshake from the original FxLMS port, unused until now). `fxlms_
closed_loop_stream.sv` + `secondary_path_fir.sv` were copied verbatim
from zu15mini. Since this project deliberately has no DMA, a new `axil_
phase4_bridge.sv` presents one AXI-stream beat per register doorbell
(`CW_P4_X_IN`/`CW_P4_D_IN`/`CW_P4_SAMPLE_COMMIT`, polling `SW_P4_Y_OUT`/
`SW_P4_E_OUT`/`SW_P4_RESULT_COUNT`) instead of adding `axi_dma`.
`CW_DPLANT_COEF_ADDR`/`DATA`/`COMMIT` load `s_test` into the digital
plant the same way `CW_COEF_*` loads `shat`. New tool command:
`kr260_axil_tool phase4 -k shat.hex -p s_true.txt -x x.txt -d d.txt -y
y_ref.txt -e e_ref.txt`, mirroring zu15mini's own
`phase4_closed_loop_test.c` sequence, plus an `ANC_PERFORMANCE` summary
(disturbance/residual RMS and attenuation in dB, both hardware-measured
and against the MATLAB reference) alongside the bit-exact PASS/FAIL.

**BRAM-inference recurrence**: `secondary_path_fir.sv`, copied verbatim,
used the same single-cycle full-array reset + zero-latency combinational
reads that `anc_fxlms_24k_bram.sv` needed a full pipeline rework for
earlier in this port -- LUTs jumped 4,787->16,639 with Block RAM tile
count unchanged, confirming the arrays dissolved into registers/mux
trees. Fixed with the same technique already proven for the main core: a
walking-clear reset state and the UG901 registered-read BRAM template for
both `y_hist`/`s_coef`, re-timed with a 1-cycle pipeline shift
(`idx>=2`/`idx==S_LEN+1`). Final: 5,950 LUTs (5.08%); both arrays fall
back to LUTRAM (same, already-accepted behavior as `shat_reg`) --
confirmed via a dedicated testbench bit-exact against the full
48000-sample reference (`tb_secondary_path_fir_ref.sv`, 0 mismatches).

**The bug**: initial hardware/simulation runs matched the MATLAB
reference exactly through sample 809, then diverged by small (growing)
amounts starting at sample 810 -- 46,557/48,000 `y` mismatches,
40,761/48,000 `e` mismatches by the end. Reproduced bit-for-bit in
simulation (`tb_phase4_integration.sv`), which made it cheap to isolate:
bypassing the new `axil_phase4_bridge.sv` entirely (driving `fxlms_
closed_loop_stream` with a hand-rolled AXI-stream master) reproduced the
identical divergence, ruling out the bridge. A Python re-implementation
of the exact MATLAB algorithm (`gen_fxlms_online_path_id_bittrue_fs_
fixed_v2.m`'s ANC loop, matched bit-exact against the reference for
verification) pinpointed the first wrong internal state to `w_ctrl[14]`
at sample 809 (205 vs the correct 206) -- traced to the `xf_hist`
circular-buffer entry from 14 samples earlier holding the wrong value. A
VCD waveform trace (`$dumpvars` on the specific pipeline registers, since
several `$display`-based read attempts hit same-edge testbench sampling
races of their own) showed the true root cause in `anc_fxlms_24k_bram.
sv`: the sequential block's `xf_reg <= sat24(acc_xf+xf_term)` (correct,
using ordinary blocking-read-before-NBA-update Verilog semantics) and the
*separate* `always_comb` write-mux block's `fa_din = sat24(acc_xf+
xf_term)` (used for the actual `xf_hist` BRAM write) are two different
processes reading the same expression with different cross-block timing
relative to `idx`'s externally-visible register value -- the comb block's
`if (idx == PATH_LEN + 1)` fires one full cycle earlier than the
sequential block's own internal check, so the write silently drops the
final tap's contribution to `xf_hist`. Small enough to be invisible while
`xf` magnitudes are small; only crosses a rounding/saturation boundary
once the adaptive filter's output has grown large enough (~sample 810 of
this specific vector set). Since `xf_hist`/`anc_fxlms_24k_bram.sv` is
shared by Phase 5 (live ANC) too, this bug was silently present during
all earlier live-loopback/live-ANC testing as well -- inaudible at
~0.04% magnitude, but a real precision bug nonetheless.

**Fix**: added a new register `xf_write_addr`, capturing the
pre-increment `xf_wr_ptr` in the same cycle as `xf_reg`. Retimed the
write-mux's `xf_hist` write to fire one cycle later (`idx == PATH_LEN +
2`), directly using the by-then-settled `xf_reg`/`xf_write_addr`
registers instead of independently recomputing the expression in a
racing process.

**Verification**: `tb_phase4_integration.sv`, full 48000 samples:
`Y_COMPARE mismatches=0`, `E_COMPARE mismatches=0`,
`PHASE4_INTEGRATION_PASS`. Rebuilt in Vivado (clean synth/impl/
bitstream), redeployed to board 2 (`192.168.2.224`). Real hardware:
`kr260_axil_tool phase4` -- `Y_COMPARE`/`E_COMPARE mismatches=0`,
`PHASE4_CLOSED_LOOP: PASS`, hardware-measured residual RMS matching the
MATLAB reference to one decimal place (914232.7 both), 14.17 dB
attenuation. `loopback -t 3` re-verified afterward (bit-exact ADC->DAC
passthrough, no faults) to confirm the shared-core fix didn't disturb the
Phase 5 live path.

**Note on an independent RTL review** (`docs/kr260_axil_fxlms_rtl_
review.md`): raised a "confirmed behavioral mismatch" in `secondary_path_
fir.sv` claiming it drops tap 0's contribution, based on a small
standalone `iverilog` reproducer. Re-verified against both a full
48000-sample bit-exact test and the exact scenario the review describes
(`s_coef[0]=0.5, y=1000, d=5000`) -- this project's own existing unit
test (`tb_secondary_path_fir.sv`) already covers precisely this case and
passes (`e=4500`, not `e=5000` as the review claims). The review's other
findings (loopback reset value/mode gating, `coef_load`-idle-only
timing, mode-3 playback path) are real but separate from this bug and
remain open follow-ups, not yet addressed.

## 11. Stage C: combined ANC + WAV record/playback in one hardware app

For a full architecture writeup (block diagrams, a file-by-file RTL
guide, and the KR260 Vivado build flow), see
`docs/kr260_axil_dma_design_report.md`. This section stays focused on
the narrative: what changed, the bugs found, and hardware verification.

`kr260_axil_dma` merges `kr260_axil`'s live ANC datapath and
`kr260_audio`'s `axi_dma`-based WAV record/playback into one bitstream,
sharing the single physical Pmod I2S2 front end. This was the next
planned stage (§1) and eliminates the previous "reflash to switch
between ANC and WAV" limitation.

**Architecture**: `axi_dma` added on `M_AXI_HPM1_FPD` (its own control
registers, `0xB000_0000`) + `S_AXI_HP0_FPD` (DDR access) -- confirmed
free of any conflict with the existing `M_AXI_HPM0_LPD`/`kr260_axil_regs`
path. `i2s_record_stream.sv`/`i2s_playback_stream.sv` reused verbatim
from `kr260_audio`, tapping the *raw* (pre ch-swap/invert) ADC samples
for recording -- those corrections are ANC-semantic, meaningless for a
literal WAV capture. **One control interface, not two**: rather than the
axi_gpio `kr260_audio` uses, `kr260_axil_regs.sv` itself was extended --
`CW_MODE` (0x68) widened 2->3 bits (new value `3'd4` = WAV, values 0-3
unchanged), a new `CW_WAV_CTRL` (0x94: replay/record enable + an
independent WAV-fabric reset bit), and four new sticky fault bits folded
into the existing `SW_AUDIO_STATUS` (0x44) word. Selecting `MODE=4`
*structurally* forces the shared FxLMS core idle via an explicit
`arbiter_mode` translation in `kr260_axil_dma_top.sv` (values 4-7 all
map to the arbiter's own idle encoding) -- not just documented
discipline, the core cannot contend for anything while WAV mode is
selected.

**Three real bugs found and fixed during hardware bring-up** (all three
passed simulation and synthesis cleanly -- none were caught until actual
hardware testing):
1. `arbiter_mode` declared `wire` but driven from `always_comb` --
   synthesis error, trivial fix (`logic`).
2. A Vivado BD quirk: after `upgrade_ip` widens `kr260_axil_regs_0`'s
   `mode` pin, the old (narrower) external port's net enters a state
   where `make_bd_pins_external` silently no-ops (no error, no new
   port) on straightforward re-externalization attempts. Deleting the
   pin's *net* first (not just the port object) clears it.
3. `dma_mm2s_tkeep`/`dma_s2mm_tkeep` were declared but never driven --
   `kr260_top.sv` ties both to `8'hFF` (the DMA's data-realignment
   engine is disabled for both channels, `c_include_{mm2s,s2mm}_dre=0`,
   so it never meaningfully drives `tkeep` itself); missing this tie-off
   broke `record` outright on real hardware (`record DMA failed at
   frame 0`) while `synth`/`impl` reported nothing.

**Also fixed, real but not the root cause of the `record` hang**: the
new independent `wav_resetn` domain (added so a WAV-only reset can never
disturb an in-flight ANC/Phase4 session, and vice versa) was initially
based on raw `pl_resetn`. Since `i2s_record_stream`/`i2s_playback_stream`'s
audio-clock-domain side is reset via `audio_active_rst_n` (itself
derived from the *shared* `dma_resetn`), an independent-from-`dma_resetn`
WAV reset can release its own pl_clk-side before the audio-domain side
of the same internal CDC FIFO has necessarily done so -- not
demonstrated to be the `record` hang's cause, but a genuine latent risk,
fixed by basing `wav_resetn` on `dma_resetn` instead of `pl_resetn`
directly (`wav_fabric_reset` still provides independent, additional
isolation on top).

**Verification results** (board `192.168.2.226`; `192.168.2.224` was
unreachable at the network level throughout this work -- unrelated to
this design): `status`/`selftest` clean. `phase4`: **bit-exact, 0/48000
mismatches, identical to the pre-Stage-C baseline** -- confirms the
shared ANC core is completely unaffected by adding the DMA subsystem.
Live ADC->DAC `loopback`: `adc_peak_q23` exactly equals `dac_peak_q23`
on every poll, matching pre-Stage-C behavior, `live_faults=0x0`. WAV
`record`: `Recorded 48000 frames`, correctly sized (144044-byte) output
files. `wav-loopback`: round-trips cleanly, 55200 frames captured with
real nonzero RMS on both channels. `report_utilization`: 9.58% LUT (up
from `kr260_axil`'s own 4.09% baseline, expected given the added DMA
subsystem), 5.90% BRAM tiles --
comfortable headroom.

**WAV `play` was silent: two real bugs in `kr260_anc_tool.c`, both now
fixed.** After deployment, `play` completed (exit 0) but produced no
audible output, with `SW_AUDIO_STATUS`'s sticky playback-underflow bit
set. Two independent, confirmed causes:
1. **Mute was never cleared for WAV commands.** `wav_enter()` (the
   common entry sequence for `play`/`record`/`wav-loopback`) calls
   `safe_init()`, which unconditionally sets `CW_OUTPUT_CTRL`'s mute
   bit. `cmd_live`/`cmd_loopback` explicitly unmute before running and
   re-mute after; the WAV commands never did. `kr260_axil_dma_top.sv`'s
   DAC-source mux forces silence whenever mute is set, *regardless of
   `MODE`* -- so WAV playback was unconditionally silenced from the
   moment Stage C reused `audio_output_stage`'s mute/fault gating for
   the WAV leg (§3.5's safety fix), independent of any DMA/FIFO
   behavior. This is a genuine Stage C regression: the original
   `kr260_audio_tool.c`/`kr260_top.sv` has no mute-gated output stage at
   all, so this bug couldn't have existed there. Fixed by clearing mute
   in `wav_enter()` and restoring it in `wav_exit()`, mirroring
   `cmd_live`/`cmd_loopback`'s own convention.
2. **`cmd_play` reset the entire `axi_dma` core before every 2000-frame
   chunk** (`CHUNK_FRAMES`, ~83ms of audio at 24kHz), stalling
   `M_AXIS_MM2S` just long enough for `i2s_playback_stream`'s 16-entry
   FIFO (~0.7ms of margin) to run dry at every chunk boundary -- for any
   file spanning more than one chunk, dozens of stall/underflow events
   throughout playback. This one is *not* a Stage C regression --
   `kr260_audio_tool.c`'s original `cmd_play()` has the identical
   per-chunk `do_reset=1` pattern, so it predates Stage C. (The already-
   working `wav-loopback`/`play_thread_fn` avoided this by resetting
   once up front for an unrelated concurrency reason -- see its own
   `do_reset` comment -- which incidentally sidesteps this bug too.)
   Fixed by resetting only before the first chunk.

Both confirmed fixed by rebuilding, redeploying, and listening on real
hardware. A separate, smaller sticky-underflow bit still gets set even
on a single-chunk (sub-2000-frame) file after the fix; traced partway
through the RTL (the underflow condition requires at least one real
sample to have already been consumed, so it can't be a "no data yet"
false trigger) but not fully root-caused -- doesn't appear to be
audible, and is left as a known, low-priority open item.

**`record` transiently hung on this board; root-caused to board state,
not Stage C, and resolved by a power cycle.** During bring-up, `record`
failed with the DMA's S2MM channel stuck (`S2MM_DMASR` reading
`0x00000000` -- neither Halted, Idle, nor any error bit) on
`192.168.2.226`. Two isolation steps nailed this down:
1. The *original, unmodified* `kr260_audio` bitstream and
   `kr260_audio_tool.c`, deployed fresh to the same board, failed
   identically -- ruling out the Stage C merge (RTL/BD/software) as the
   cause. `MM2S` (DDR-read, used by `play`) worked correctly in both
   designs throughout; only `S2MM` (DDR-write, used by `record`) was
   affected.
2. BD inspection confirmed `Data_MM2S`/`Data_S2MM` have byte-identical
   address maps, and `M_AXI_MM2S`/`M_AXI_S2MM` reach the same physical
   `S_AXI_HP0_FPD` PS port through separate `axi_smc` slave ports --
   ruling out an address-map or BD-wiring asymmetry. Since `axi_dma` is
   pure PL fabric logic, fully reset on every bitstream reprogram, and
   the identical S2MM-only symptom reproduced across two independently
   rebuilt bitstreams, this pointed at board state that survives PL
   reconfiguration -- e.g. PS-side HP0 port configuration (QoS/ID-width,
   set at boot) left in a bad state by one of the other, unrelated
   firmware bundles this shared board runs (`RUNBOOK.md` §2), or a
   genuine write-channel bus wedge of the kind `RUNBOOK.md` §8 already
   documents this board being prone to.

**Resolution**: a physical power cycle of `192.168.2.226` cleared it.
Immediately after, a fresh redeploy of `kr260_axil_dma` (both the
`tkeep` and reset-domain fixes already in place) ran the full
regression above cleanly, `record` included -- confirming the earlier
hang was a recoverable board-state condition, not a defect in this
design, `kr260_audio`, or their shared `axi_dma` integration.

**Merged software**: `kr260_anc_tool.c` (new, under `kr260_dma/sw/`)
combines every command from both `kr260_axil_tool.c` and
`kr260_audio_tool.c` under one CLI, mapping `kr260_axil_regs` +
`axi_dma` + `u-dma-buf` at startup. Zero behavior change to any
individual command except: WAV commands now select `MODE=4` on entry
and restore `MODE=2` on exit; `kr260_audio_tool`'s WAV-file `loopback`
is renamed `wav-loopback` to resolve the name collision with the ANC's
own live ADC->DAC `loopback`; a couple of `kr260_audio_tool.c`'s getopt
letters were reassigned to avoid colliding with `kr260_axil_tool.c`'s
existing ones (see the tool's own `usage()`/header comment for exact
mapping). See `RUNBOOK.md`/`LAB_GUIDE.md` for updated operator
instructions.

## 12. `live -s shat.hex` never actually used the loaded shat (found via the calibration test mode, but predates Stage C entirely)

While using the host-injected reference/error calibration procedure
(§11's tone/demo test mode, `LAB_GUIDE.md` §7) to align levels,
`live -s shat_final_q23_hex.txt` consistently showed `dac_peak_q23=0`
for the entire run, no matter how long or how strong the injected
signal -- not a slow ramp, not a fault, just permanently silent.

**Root cause, confirmed via RTL simulation
(`kr260_dma/fpga/tb/tb_live_shat_persistence.sv`), and a genuine,
longstanding bug present since live mode was first built -- not
something Stage C introduced.** `cmd_live()`'s first action is
`safe_init()`, which pulses `CW_DMA_RESET`. That resets the entire
shared FxLMS core via `anc_fxlms_24k_bram.sv`'s `CLR_ALL` walking clear,
which zeroes `shat` along with everything else. But `main()`'s `live -s
shat.hex` handling loaded the coefficients *before* calling `cmd_live()`
-- so the load was always wiped out before `live` ever processed a
single ADC sample. With `shat=0`, the filtered-reference term
`xf_hist = dot(shat, x_hist)` is always `0`, so every `w_ctrl` update
term (`mu_anc * e * xf`) is `mu_anc * e * 0 = 0` -- the adaptive filter
can never move off zero, and `y_out = dot(w_ctrl=0, x_hist)` stays
exactly `0` forever, regardless of the actual input signal. Checked the
original standalone `kr260_axil_tool.c`: it has the *exact same*
`safe_init()` and the exact same load-before-reset ordering in `main()`
-- this bug has been present since Phase 5 live mode was first built.

Confirmed definitively via `tb_live_shat_persistence.sv`: feeding the
real `shat_final_q23_hex.txt`/`x_q23_int.txt`/`d_q23_int.txt` content
into `fxlms_live_stream`+`fxlms_core_arbiter` directly, loading shat
*before* the core returns to idle after reset (reproducing the bug)
gave `sa_dout` (the shat tap read during the dot product) reading `0`
for every tap despite real, nonzero coefficients -- `w_ctrl` never left
`0` across thousands of samples while a bit-exact software oracle (same
math as `matlab/investigate_live_zero_output.m` and
`tb_phase5_serial.sv`'s own oracle) predicted it should. This also
answered a real question about the calibration test content itself: with
shat properly loaded, the oracle predicts `y[n]` **saturates to full
scale within ~4000 samples and stays there** for this specific pairing
(`calibration_anc_demo` + `shat_final_q23_hex.txt` fed open-loop through
`live`, where `err_in` never reflects the core's own output -- a
genuinely unstable configuration, not a nice cancellation demo; that
part of the test-mode design is a separate, still-open issue, not fixed
here).

**Fix**: moved the shat load to *inside* `cmd_live()`, positioned after
`safe_init()` returns -- verified safe by timing margin alone
(`safe_init()`'s own `delay_ms(1)+delay_ms(1)` take ~2ms; the hardware's
post-reset walking clear, `CTRL_LEN`=1050 cycles at ~100MHz, completes
in ~10.5us). Verified three ways: `tb_live_shat_persistence.sv` now
passes bit-exact against the software oracle for 2000 samples
(`LIVE_SHAT_PERSISTENCE_PASS`); real hardware on `192.168.2.226` now
shows `dac_peak_q23` responding proportionally to input level and gain
instead of staying stuck at exactly `0`; and the full hardware
regression (`phase4`, live loopback, play/record/wav-loopback) still
passes cleanly, confirming nothing else regressed.

The identical bug and identical fix (move the `shat` load to inside
`cmd_live()`, after `safe_init()` returns) were also applied to the
original standalone `kr260_axil_tool.c` -- confirmed present there with
the exact same structure (noted above), so it gets the exact same fix.
Verified with a clean `gcc -O2 -Wall -Wextra` build (zero warnings); not
separately verified on real hardware, since that tool targets the
standalone `kr260_axil` design rather than `kr260_axil_dma`/board
226 -- the fix is a byte-for-byte structural match to the
already-hardware-verified `kr260_anc_tool.c` fix, and
`tb_live_shat_persistence.sv` exercises the identical shared-core RTL
both tools drive, so this is considered sufficient verification.

## 13. One-board live ANC plus DDR microphone capture

For the laboratory acoustic test, `kr260_axil_dma` now supports
`kr260_anc_tool live-record`. The existing raw ADC-to-S2MM stream can
run while `MODE=2` live FxLMS is active; the command keeps the DMA
buffer and FxLMS core independent. It collects three seconds of
ANC-off baseline, up to 24 seconds of live ANC, and three seconds of
post-ANC baseline in one continuous capture. Each 64-bit DMA frame
contains left/right 24-bit ADC samples and an ANC-on marker in padding
bit 24. The tool copies received frames into DDR-backed arrays and
writes two WAVs plus the marker boundaries afterward. `i2s_record_stream`
now gates audio-domain FIFO writes with synchronized record enable, so
the FIFO stays quiet while record enable is low. Exact hardware capture
termination is added by the REC2 correction in section 14 below.

Verified on `192.168.2.224` with a quiet 300 Hz stereo tone from the
host line output into the I2S2 ADC. A full 30-second run captured
720000 frames on each channel; the marker spanned frames 72003..648011,
both WAVs contained nonzero unclipped samples, and the post-run status
showed `wav_record_ovf=0`, `live_faults=0x0`, and a locked audio clock.
The bitstream built successfully with positive timing slack, and the
KR260 unit suite passed. On the updated board, `selftest` passed,
Phase 4 stayed bit-exact (0/48000 Y and E mismatches, 14.17 dB), live
loopback showed equal ADC/DAC peaks, and WAV record/play/loopback
completed. WAV playback's previously documented sticky underflow can
still appear after `play`; it did not affect the capture test.

This bench setup fed the codec directly from the host line output,
without a real acoustic secondary path. It validates simultaneous
capture and live processing, **not acoustic attenuation**. Use the
physical microphones and speakers and a newly identified `shat` for
the measurement procedure in
`lab/guides/ONE_BOARD_LIVE_CAPTURE_TEST_PLAN.md`.


## 14. REC2 recording FIFO correction (2026-09-30)

The acoustic tests exposed recording loss from the 16-frame FIFO and
one-frame DMA transactions. A second issue was the time between collecting
the requested frames and software clearing record enable: ADC writes could
continue and overflow even after a complete prefix had been captured.

The combined top now uses 256-frame packets, a 4096-frame FIFO implemented
with six RAMB36 tiles, and a hardware frame limit. The final partial packet
also carries TLAST. The matching tool arms the limit, checks the REC2
capability register, and rejects overflow in every recording command.
The shared FIFO has an optional unreset memory-read register to permit
block-RAM inference; its pointers and valid flag retain their resets.
See `kr260_axil_dma_design_report.md` section 3.7 for the interface details.

Packet/stall, legacy record, playback, DAC CDC, and register simulations
passed using Verilator (the Xcelium environment is absent on this host).
Vivado 2024.2 built the candidate with setup/hold slack of 1.266/0.010 ns.
The tool compiled on the aarch64 board and correctly rejected the old image.

The candidate is in `kr260_dma/fpga/app_axil_dma_rec2/`, with matching XSA
`kr260_dma/fpga/kr260_axil_dma_rec2_top.xsa`. Evidence and a prepared board
validation script are in `lab/results/2026-09-30_fifo_fix/`. The board's IP changed to 192.168.1.138; the image was loaded there on
2026-10-01 as `kr260_axil_dma_rec2`. The matching tool is
`~/kr260_axil_dma/rec2_test/kr260_anc_tool`.

Selftest, bit-exact Phase4 (0/48000 Y/E mismatches), record lengths
1/256/513/48000/720000, ten 50 ms process pauses, and a 400 ms pause across
capture termination all passed with zero recording overflow. Low-gain live
loopback, play, and WAV loopback also completed. Two live-record attempts
failed with `live_faults=0x4` while recording overflow remained zero.
These runs are invalid for ANC measurements. Full live-ANC acceptance has
therefore not passed; the previous normal app/tool were retained while the
REC2 app remains loaded. Logs and `validation.json` preserve both failed
attempts and the passing transport checks. The known playback sticky
underflow appeared after WAV playback.


## 15. Live-record shutdown race behind fault 0x4 (2026-10-05)

Repeated 500 Hz live-record trials on 192.168.1.138 alternated between clean
completion and `live_faults=0x4`, with clock lock and zero recording overflow.
An RTL review found a deterministic defect in the live-to-idle transition.

`cmd_live_record()` mutes the speaker and changes `CW_MODE` from live to idle
after its ANC interval, but keeps audio enabled for the trailing three-second
raw-ADC baseline. The previous `fxlms_core_arbiter` mux immediately replaced
the live error/valid inputs with mode-3 zeros. A sample still in `ANC_DOT`
then entered `ANC_ERR_WAIT` with no possible error-valid event. The monitor's
4096-cycle processing deadline latched bit 2. A switch after the error was
accepted did not stall, making the fault depend on the software write's phase
within the audio frame. A switch at `ANC_ERR` could also corrupt the final
update by replacing the microphone error with zero.

The corrected arbiter captures the wrapper's mode when the core is idle and
retains that wrapper's inputs throughout the busy transaction. It returns to
the software-selected mode once the core is idle. New wrappers must still
respect the existing idle/transaction-input-hold contract; this does not queue
start requests. The fix is mirrored in root RTL. Fault detection thresholds,
REC2 DMA packetization, register layout and FxLMS arithmetic are unchanged.

`tb_live_mode_drain.sv` reproduces the old fault using the full-size KR260 core
and monitor while valid frame pulses continue. The fixed design passes 28
ANC/ID stop-phase and destination cases, including exact final-controller and
SHAT comparisons with an uninterrupted reference. The existing 2000-sample
live-SHAT oracle regression and fault-monitor unit tests pass with Verilator.
Both mode-drain and live-SHAT tests are now included in `run_units.sh`.

Build and board validation evidence is maintained in
[`lab/results/2026-10-05_live_mode_drain_fix/`](../lab/results/2026-10-05_live_mode_drain_fix/README.md).
This is a reproduced cause of bit 2, not a claim that all possible bit-2
faults have the same cause: missing ADC frames or a genuinely stalled core
must still trigger that fault.

On 2026-10-06 the corrected image was deployed to 192.168.1.138 as the separate
`kr260_axil_dma_drain` app (SHA-256
`d8a4d7ed9f76cecffa1e1303a97af0e1acda950513ea54d779d5a1d175f2ca03`).
Vivado timing passed at 1.382 ns setup / 0.010 ns hold. The matching tool was
compiled on the board at `~/kr260_axil_dma/drain_test/kr260_anc_tool`.
Selftest, clock/record checks and bit-exact Phase4 passed (0/48000 Y/E
mismatches, 14.17 dB). Twenty short live start/stop captures and a full
30-second capture passed with zero live faults, recording overflow and drops.
Capture lengths and ANC markers were verified. These runs used zero speaker
output gain and establish transport/shutdown verification, not acoustic
attenuation. The former REC2 app remains available; boot default is unchanged.
