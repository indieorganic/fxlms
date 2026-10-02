# kr260_axil_dma: FPGA design report

For the latest REC2 image, its RTL interfaces, and matching software
commands, see [KR260 REC2 FPGA design and software report](kr260_rec2_design_report.md).

This is a reference design report for `kr260_axil_dma` -- the combined
live-ANC + WAV-record/playback FPGA implementation running on the Kria
KR260 (Zynq UltraScale+, part `xck26-sfvc784-2LV-c`). It covers the
system architecture, every RTL file that makes up the design, and the
Vivado/KR260 build flow used to turn the RTL into a deployable app
bundle. For narrative history (why the design evolved the way it did,
bugs found along the way, hardware verification results) see
`docs/kr260_axil_live_anc_port.md`, especially its section 11 for this
specific combined design. For day-to-day operation see
`lab/guides/RUNBOOK.md` and `lab/guides/LAB_GUIDE.md`.

## 1. What this design does

One bitstream, one AXI4-Lite control interface, one physical Pmod I2S2
stereo codec, three mutually-exclusive operating modes selected by a
single register:

- **Live FxLMS active noise cancellation** over real I2S audio (mic in,
  speaker out), with online secondary-path identification.
- **Phase 4**: a fully-digital, bit-exact closed-loop regression against
  MATLAB reference vectors -- no live audio, used as the project's
  acceptance test for the adaptive-filter core itself.
- **WAV record/playback** via `axi_dma`, driven directly from userspace
  through UIO (no kernel DMA driver in the data path).

Live ADC->DAC loopback (bypassing the ANC core entirely) is also
available as a diagnostic path, toggled by its own `CW_LOOPBACK_CTRL`
register bit independently of `MODE` -- it overrides whatever the FxLMS
wrapper would otherwise drive to the DAC whenever the shared I2S front
end is enabled, regardless of which `MODE` is selected (it has no
audible effect while `MODE`=WAV specifically, since the DAC-source mux
then picks WAV playback instead of the ANC/loopback output entirely --
see §3.5). The raw ADC record DMA may also run during live ANC; it
passively copies input frames and never arbitrates for the FxLMS core.
Only one of ANC/Phase4/WAV playback is ever active; selecting WAV mode
*structurally* forces the
shared FxLMS core idle (not just an operator convention -- see section
3.3).

## 2. Block diagram

### 2.1 PS/PL split

```
                              Zynq UltraScale+ (PS)
  ┌────────────────────────────────────────────────────────────────────┐
  │  Cortex-A53 (Linux, xmutil/UIO userspace)                          │
  │        │ mmap /dev/uioN                    │ mmap /dev/uioM        │
  │        │ (kr260_axil_regs UIO)              │ (axi_dma UIO)        │
  └────────┼─────────────────────────────────────┼──────────────────────┘
           │ M_AXI_HPM0_LPD (AXI4-Lite)          │ M_AXI_HPM1_FPD (AXI4-Lite,
           │                                     │  axi_dma's own S_AXI_LITE
           │                                     │  control registers)
  ┌────────┼─────────────────────────────────────┼──────────────────────┐
  │        ▼                                     ▼                     │
  │  ┌───────────────┐                    ┌───────────────┐            │
  │  │ kr260_axil_    │                   │   axi_dma_0    │            │
  │  │ regs_0 (IP)    │                   │  (Xilinx IP,   │            │
  │  │ AXI4-Lite slave│                   │  simple/non-SG,│            │
  │  │ register bank  │                   │  64-bit, no DRE)│           │
  │  └───────┬────────┘                    └──┬─────────┬──┘            │
  │          │ flat scalar ports               │M_AXI_MM2S│M_AXI_S2MM   │
  │          │ (~50 wires, see §4)             │(read)    │(write)      │
  │          ▼                                 ▼          ▼             │
  │   kr260_axil_dma_top.sv            ┌────────────────────┐           │
  │   (this design's RTL,          S_AXI_HP0_FPD (PS DDR port,          │
  │    outside the BD)              via axi_smc, separate R/W channels) │
  │          │  AXI4-Stream M_AXIS_MM2S / S_AXIS_S2MM (external BD ports,│
  │          │  wired straight into kr260_axil_dma_top.sv)              │
  │  Block Design "kria_axil_kit" (Vivado BD, kr260_axil_dma.bd)        │
  └───────────────────────────────────────────────────────────────────┬─┘
                                                                        │
                         Pmod I2S2 (PMOD1, off-chip)  ◄─────────────────┘
                         ADC (mic in) + DAC (speaker out)
```

The PS side is entirely inside the Vivado Block Design
(`kria_axil_kit`): `zynq_ultra_ps_e_0`, two AXI interconnect/smartconnect
paths (one for the register bank on `M_AXI_HPM0_LPD`, one for
`axi_dma_0` on `M_AXI_HPM1_FPD` + `S_AXI_HP0_FPD`), `proc_sys_reset_lpd`,
and the `kr260_axil_regs_0` IP itself. Everything downstream of the BD's
external ports -- the whole audio/ANC/I2S datapath -- is hand-written
SystemVerilog in `kr260_axil_dma_top.sv` and its instantiated modules,
outside the BD.

### 2.2 RTL datapath (inside `kr260_axil_dma_top.sv`)

```
                         ┌─ audio_clk domain (~24.576 MHz RX) ──────────────────────┐
                         │                                                          │
 i2s_adc_sdata ──► i2s_rx ──► adc_left/right_q23 ──► [ch_swap/ref_invert/err_invert]│
                         │        │                          │                     │
                         │        │ (raw, pre-swap)           ▼                     │
                         │        ▼                    adc_ref_q23/adc_err_q23      │
                         │  i2s_record_stream                 │                     │
                         │  (audio_cdc_fifo)                  │                     │
                         └────────┼──────────────────────────┼──────────────────────┘
                                  │ pl_clk domain (via CDC)    │ pl_clk domain (via CDC)
                                  ▼                             ▼
                          S_AXIS_S2MM (WAV)              fxlms_live_stream
                          (own reset: wav_resetn)         (audio_cdc_fifo x2:
                                                            adc_cdc, dac_cdc)
                                                                 │
                                                                 ▼
                                                     ┌── fxlms_core_arbiter ──┐
                              register-driven ──►    │  (mode-muxed request/  │  ◄── fxlms_closed_loop_stream
                              axil_phase4_bridge      │   response bundle)     │      (Phase 4: secondary_path_fir
                                                       └───────────┬───────────┘       models the acoustic path)
                                                                   ▼
                                                       anc_fxlms_24k_bram
                                                       (shared FxLMS/NLMS core:
                                                        u_hist/shat/x_hist/
                                                        xf_hist/w_ctrl in BRAM)
                                                                   │
                                  ┌────────────────────────────────┘
                                  ▼
                         fxlms_live_stream (y_out_audio, audio_clk domain)
                                  │
                                  ▼ (loopback mux: live ANC output OR raw ADC passthrough)
                         audio_output_stage (gain/ramp/limiter/mute, force_mute on any fault)
                                  │
                    ┌─────────────┴─────────────┐
                    ▼ (MODE==WAV: playback_*)    ▼ (else: ANC/loopback output)
       i2s_playback_stream ◄── M_AXIS_MM2S      dac_left/right_q23
       (audio_cdc_fifo, wav_resetn)                   │
                    └─────────────┬─────────────┘
                                  ▼
                         audio_dac_cdc_upsample (2x zero-order-hold,
                         audio_clk -> audio_clk_tx, ~49.152 MHz TX)
                                  │
                                  ▼
                              i2s_tx ──► i2s_dac_sdata (Pmod I2S2 DAC)
```

Two independent clock domains cross each other only through
`audio_cdc_fifo` instances (a hand-written Gray-code async FIFO, never a
raw multi-bit signal): `pl_clk` (~100 MHz fabric clock, where the FxLMS
core, register bank, and `axi_dma` all live) and the two MMCM-generated
audio clocks, `audio_clk` (~24.576 MHz, I2S RX/ADC rate) and
`audio_clk_tx` (~49.152 MHz, I2S TX/DAC rate, exactly 2x `audio_clk` so
the DAC path can use a simple zero-order-hold upsample with no phase
counter).

## 3. Key architectural decisions

### 3.1 One shared FxLMS core, mode-arbitrated

`anc_fxlms_24k_bram` (the actual adaptive-filter engine) is instantiated
exactly once, inside `fxlms_core_arbiter`. Three "wrapper" modules --
`fxlms_live_stream` (live I2S), `fxlms_closed_loop_stream` (Phase 4), and
a third, currently-unused Phase-3-replay slot -- each present their own
request bundle (`sample_tick`/`x_in`/`err_in`/...) to the arbiter, which
muxes exactly one bundle through to the core based on `mode` and
broadcasts the core's response (`y_out`/`y_valid`/`idle`) back to all
three. Only the wrapper currently selected by `mode` ever asserts its
own request signals, so an inactive wrapper simply has nothing to react
to -- no separate gating logic is needed at the arbiter level beyond the
mux itself.

### 3.2 One AXI4-Lite register interface, not two

An earlier draft of this design added a second, separate `axi_gpio` IP
purely for WAV control (mirroring how the standalone `kr260_audio`
design works). This was replaced with extending `kr260_axil_regs.sv`
itself: `CW_MODE` widened from 2 to 3 bits (value `4` = WAV), a new
`CW_WAV_CTRL` register (replay/record enable + an independent WAV-only
reset bit), and four new sticky fault bits folded into the existing
`SW_AUDIO_STATUS` word. One control interface, one CLI tool
(`kr260_anc_tool`) for the whole combined design.

### 3.3 WAV mode structurally idles the ANC core

`fxlms_core_arbiter` only understands a 2-bit mode (Phase3/Phase4/live/
idle). `kr260_axil_dma_top.sv` translates the register file's 3-bit
`mode` into that 2-bit `arbiter_mode` explicitly (not by truncation --
truncating `3'd4` (WAV) down to 2 bits would alias onto a *real*
Phase3/4/5 encoding, a real footgun): values `4`-`7` (WAV and all
reserved values) all map to the arbiter's idle encoding. Selecting WAV
mode doesn't just document that software shouldn't also run ANC -- the
shared core has no live request bundle to consume in that state, full
stop.

### 3.4 Two independent reset domains for DMA vs. WAV datapath

`dma_reset_ctrl` (a small 4-stage release synchronizer) is instantiated
twice: once for the whole shared-core/register fabric
(`dma_resetn`, driven by `CW_DMA_RESET`), and once more for the WAV
datapath specifically (`wav_resetn`, driven by `CW_WAV_CTRL`'s
`wav_fabric_reset` bit) -- because `axi_dma`'s own Reset bit resets the
*entire* DMA IP regardless of which channel issues it (Xilinx PG021), a
WAV-only reset must not be able to blow away an in-flight ANC/Phase4
session, and vice versa. `wav_resetn` is deliberately based on
`dma_resetn` (not raw `pl_resetn`) rather than being a fully independent
lineage: `i2s_record_stream`/`i2s_playback_stream`'s own internal
`audio_cdc_fifo` has its audio-domain-side reset derived from
`dma_resetn` too, and a mismatched lineage was confirmed on real
hardware to desync the FIFO's two sides and hang every S2MM transfer.

### 3.5 WAV playback still respects mute/fault gating

The DAC source mux (`dac_source_left/right_q23` in
`kr260_axil_dma_top.sv`) selects between the ANC/loopback output path
and the WAV playback samples based on `mode`, but explicitly forces
silence under the exact same condition (`!audio_mmcm_locked ||
fault_a2 || output_mute_a2`) that `audio_output_stage`'s own
`force_mute` input already uses. An earlier draft routed WAV playback
straight to the DAC, bypassing this gating entirely -- fixed as a real
safety-discipline bug before this design was ever deployed to hardware.

### 3.6 Simultaneous live ANC and DDR capture

`i2s_record_stream` copies raw ADC left/right frames to the S2MM DMA
regardless of the FxLMS arbiter mode. Its record-enable bit crosses into
the audio clock domain before allowing FIFO writes. This keeps the FIFO
quiet outside a capture. Each 64-bit DMA frame retains the existing two
24-bit samples and uses padding bit 24 as an ANC-active marker; ordinary
WAV recording sees that bit as zero and ignores it. The marker is sampled
with the ADC frame after a two-flop synchronization of the live-mode and
mute controls.

`kr260_anc_tool live-record` starts S2MM before enabling audio, collects
three seconds of baseline, selects live mode for `-t` seconds, then
returns to idle for three seconds. Each DMA beat is copied to DDR-backed
process arrays, along with its marker. The REC2 interface transfers
256 stereo frames per S2MM packet (10.67 ms at 24 kHz), with `TLAST` on
the last frame of each packet and on the final partial packet. The command caps
the total requested capture at 30 seconds and writes two mono WAV files
plus a marker text file containing the ANC frame boundaries. Record FIFO
overflow, DMA failure, clock unlock, an ANC fault, or a missing/fragmented
marker makes the command fail. The capture path never applies backpressure
to the ANC core.

### 3.7 REC2 recording FIFO correction (2026-09-30)

The previous combined design had a 16-frame record FIFO (0.67 ms) and
asserted `TLAST` on every frame. Its userspace DMA loop therefore required
24,000 transfers per second and could lose samples during ordinary Linux
scheduling delays. It also continued accepting ADC frames after software
had collected the requested count; a delayed cleanup could report overflow
even when the saved prefix was complete.

The combined top now selects a 4096-frame FIFO and 256-frame packets,
reducing the steady transfer rate to 93.75 packets/s and providing about
170.7 ms of buffering from empty. The shared `audio_cdc_fifo` now has an
optional unreset memory-read register (`RESET_READ_DATA=0`); the recording
bridge uses it to permit dual-clock block-RAM inference (six RAMB36 tiles
for the 4096 × 50-bit record FIFO). Pointers and
`rd_valid` still reset, and the bridge ignores read data until valid. Other
consumers retain the previous read-data reset by default. The core and
board copies of this FIFO are kept identical.

This is finite buffering, not a guarantee
against arbitrary process suspension. Raw left/right samples and ANC marker
packing are unchanged. The legacy standalone audio top retains its original
one-frame packets through the module's default parameters.

Before enabling recording, software programs `CW_RECORD_FRAMES`; writes
while record-enable is set are ignored. The stable limit and enable cross
into the audio domain through two registers. The recorder counts ADC frame
attempts, stops at the limit, and emits the final partial packet. Dropped
frames still consume the limit, so an overflowing capture fails rather than
silently extending its time window. Reset the WAV fabric between captures.

The matching tool checks `SW_RECORD_CAPS == 0x52454332` before recording,
sets the limit for `record`, `live-record`, and `wav-loopback`, and resets
S2MM once per capture instead of once per frame. All three commands reject
record overflow. Deploy the REC2 image and matching tool together; the new
tool rejects an older image, and an old tool cannot arm the new finite
recorder (the frame limit resets to zero).

`tb_i2s_record_packets` checks exact samples, channel/marker packing, AXIS
stability during backpressure, 1/256/513-frame lengths, a 6000-frame capture
with a 50 ms consumer stall, and ADC activity after capture completion.
It also checks that a 210 ms stall still reports overflow. The register
test checks capability readback and write protection of an armed limit.
Both are included in `sim/run_units.sh`.

## 4. Register map summary

Full detail lives in `kr260_axil_regs.sv` itself (each field is a
`localparam` with an inline comment); this is the summary.

| CTRL (write) | Addr | Purpose |
|---|---|---|
| `CW_SCRATCH` | 0x00 | Loopback-tested scratch word |
| `CW_DMA_RESET` | 0x04 | bit0: reset shared-core/register fabric (`dma_resetn`) |
| `CW_AUDIO_ENABLE` | 0x08 | bit0: enable the shared I2S front end |
| `CW_AUDIO_CTRL` | 0x0C | ch_swap / ref_invert / err_invert |
| `CW_OUTPUT_GAIN` | 0x10 | Q1.23 output gain |
| `CW_OUTPUT_CTRL` | 0x14 | mute (bit0), gain ramp step (bits 15:8) |
| `CW_LIMITER_THRESHOLD` | 0x18 | Q1.23 output limiter threshold |
| `CW_ID_ENABLE` | 0x1C | bit0: run secondary-path ID instead of ANC |
| `CW_WATCHDOG_CYCLES` | 0x20 | software watchdog period |
| `CW_HEARTBEAT_COMMIT` | 0x24 | doorbell: pet the watchdog |
| `CW_COEF_ADDR`/`CW_COEF_DATA`/`CW_COEF_COMMIT` | 0x28/0x2C/0x30 | load `shat` coefficients |
| `CW_SHAT_READ_ADDR` | 0x34 | read back a `shat` tap (paired with `SW_SHAT_READ_DATA`) |
| `CW_RECORD_SOURCE_RAW` | 0x38 | diagnostic AXIS tap format select |
| `CW_STATUS_CLEAR_COMMIT` | 0x3C | doorbell: clear sticky fault bits |
| `CW_LOOPBACK_CTRL` | 0x64 | direct ADC->DAC passthrough enable + channel select |
| `CW_MODE` | 0x68 | `0`=Phase3(unused) `1`=Phase4 `2`=live(default) `3`=idle `4`=WAV `5-7`=reserved(idle) |
| `CW_DPLANT_COEF_ADDR`/`_DATA`/`_COMMIT` | 0x6C/0x70/0x74 | load Phase 4's digital-plant coefficients |
| `CW_P4_X_IN`/`CW_P4_D_IN`/`CW_P4_SAMPLE_COMMIT` | 0x78/0x7C/0x80 | submit one Phase 4 sample |
| `CW_WAV_CTRL` | 0x94 | replay_enable / record_enable / fabric_reset |
| `CW_RECORD_FRAMES` | 0xA4 | REC2 frame limit; reset 0; writes accepted only while recording disabled |

| STATUS (read-only) | Addr | Purpose |
|---|---|---|
| `SW_VERSION` | 0x40 | `0x46584C31` ("FXL1") |
| `SW_AUDIO_STATUS` | 0x44 | clk_locked + 8 sticky overflow/underflow bits (ADC/DAC/playback/record) |
| `SW_ID_COMPLETED` | 0x48 | secondary-path ID sample counter |
| `SW_LIVE_FAULTS` | 0x4C | `audio_fault_monitor` fault bits |
| `SW_ADC_PEAK`/`SW_DAC_PEAK` | 0x50/0x54 | peak-magnitude meters |
| `SW_SHAT_READ_DATA` | 0x58 | paired with `CW_SHAT_READ_ADDR` |
| `SW_CAPTURE_DROP_COUNT` | 0x5C | diagnostic-tap drop counter |
| `SW_SCRATCH_ECHO` | 0x60 | loops `CW_SCRATCH` back |
| `SW_P4_Y_OUT`/`SW_P4_E_OUT`/`SW_P4_RESULT_COUNT` | 0x84/0x88/0x8C | last completed Phase 4 sample |
| `SW_CORE_IDLE` | 0x90 | bit0: shared FxLMS core idle |
| `SW_RECORD_CAPS` | 0xA0 | `0x52454332` ("REC2"): 256-frame packets and finite recording |

## 5. RTL file guide

Grouped by role; every file here is actually instantiated (directly or
transitively) by `kr260_axil_dma_top.sv`.

### 5.1 Top level and control

- **`kr260_axil_dma_top.sv`** -- the top-level module (§2.2's datapath
  diagram). Instantiates the Vivado BD wrapper, both `dma_reset_ctrl`
  instances, the audio MMCM and its 4 reset-synchronizer chains (RX/TX x
  reset/enable), the `arbiter_mode`/`wav_mode` translation, the I2S
  front end, the FxLMS core arbiter + both its wrapper streams, the WAV
  record/playback streams, the output stage, peak meters, the DAC
  upsampler, and I2S TX. Everything the rest of this section describes
  is wired together here.
- **`kr260_axil_regs.sv`** -- the AXI4-Lite register bank (§4). A
  Vitis-HLS-style two-FSM slave (WRIDLE/WRDATA/WRRESP write side,
  RDIDLE/RDDATA read side, `control_s_axi.sv`-derived skeleton) with a
  flat, fully combinational STATUS read mux and a synchronous CTRL write
  decode. Doorbell registers (`*_COMMIT`) use the AXI write-handshake
  itself as the "new event" pulse -- no software-side value-change
  tracking needed. Packaged separately as a Vivado IP-XACT component
  (§6.1) so it can live inside the Block Design as a real, UIO-visible
  peripheral.
- **`fxlms_pkg.sv`** -- shared `q23_t` typedef and Q1.23 saturating
  multiply helpers (`sat24`, `q23_mul`, `q23_mul3`), used by the FxLMS
  core and its neighbors so every module agrees on the exact same
  fixed-point saturation semantics.
- **`dma_reset_ctrl.sv`** -- a small, generic 4-stage release
  synchronizer: asynchronous assert (so a stuck AXI bus doesn't prevent
  reset), synchronous de-assert. Instantiated twice (§3.4).

### 5.2 I2S front end and clocking

- **`audio_clk_gen.sv`** -- derives MCLK/BCLK/LRCLK and framing helpers
  (`bclk_rise_en`/`bclk_fall_en`/`bit_pos`) from one free-running 10-bit
  counter per audio clock domain, so `i2s_rx.sv`/`i2s_tx.sv` never
  reconstruct bit-position tracking independently. Instantiated twice
  (RX domain off `audio_clk`, TX domain off `audio_clk_tx`).
- **`i2s_rx.sv`** -- I2S ADC deserializer, entirely in the `audio_clk`
  domain (a 2-flop synchronizer on the one genuinely asynchronous input,
  the ADC's serial data pin). Produces `adc_left_q23`/`adc_right_q23`
  plus a one-cycle `frame_valid` pulse per stereo frame.
- **`i2s_tx.sv`** -- I2S DAC serializer, mirror image of `i2s_rx.sv`,
  entirely in the `audio_clk_tx` domain.
- **`clk_wiz_audio`** -- a Vivado Clocking Wizard IP (not hand-written
  RTL; `kr260_axil_dma/kr260_axil_dma.srcs/sources_1/ip/clk_wiz_audio/`),
  one MMCME4 generating `audio_clk` (CLKOUT1, divide 59) and
  `audio_clk_tx` (CLKOUT0, fractional divide 29.5) from the 25 MHz board
  oscillator (pin C3) -- the exact 2:1 divide ratio is what lets
  `audio_dac_cdc_upsample.sv` use a phase-counter-free zero-order-hold.

### 5.3 Clock-domain crossing

- **`audio_cdc_fifo.sv`** -- the one CDC primitive used everywhere a
  signal crosses between `pl_clk` and either audio clock: a small
  dual-port memory, Gray-coded read/write pointers, 2-flop synchronizers
  each direction. Hand-written (not a Xilinx XPM macro) so it stays
  independently simulatable in Xcelium. Instantiated inside
  `i2s_record_stream`, `i2s_playback_stream`, `fxlms_live_stream` (x2),
  and `audio_dac_cdc_upsample`.
- **`i2s_record_stream.sv`** -- bridges raw ADC samples (`audio_clk`) to
  one 64-bit AXI4-Stream beat per stereo frame (`pl_clk`, feeding
  `S_AXIS_S2MM`). Taps the ADC *before* channel-swap/invert correction
  deliberately -- that correction is ANC-semantic, meaningless for a
  literal WAV capture.
- **`i2s_playback_stream.sv`** -- the mirror image: one 64-bit AXI4-
  Stream beat per stereo frame (`M_AXIS_MM2S`, `pl_clk`) to
  `playback_left/right_q23` (`audio_clk`), read-ahead-and-hold so an
  empty FIFO at a frame boundary repeats the last sample rather than
  glitching.
- **`audio_dac_cdc_upsample.sv`** -- crosses the DAC sample pair from
  `audio_clk` (~24 kHz frame rate) to `audio_clk_tx` (~48 kHz), which
  falls out as a natural 2x zero-order-hold upsample given the exact 2:1
  clock ratio (§5.2).

### 5.4 FxLMS core and mode wrappers

- **`anc_fxlms_24k_bram.sv`** -- the adaptive-filter engine itself: an
  FSM implementing NLMS-based secondary-path identification (`ID_DOT`/
  `ID_UPDATE`) and FxLMS active cancellation (`ANC_DOT`/`ANC_UPDATE`),
  operating on five BRAM-inferred arrays (`u_hist`, `shat`, `x_hist`,
  `xf_hist`, `w_ctrl`) through the canonical UG901 registered-read
  template (real Xilinx BRAM has no zero-latency combinational read
  port -- confirmed by isolated synthesis testing that this is a hard
  hardware constraint, not an RTL style choice). Every dot-product/
  update loop is pipelined to match that one-cycle read latency, with
  two shared, registered DW x DW multiply lanes (`mac0`/`mac1`) plus one
  dedicated wide multiplier for the NLMS normalized-gain step, instead
  of many separate inline multiplies -- the refactor that actually
  removed a nested-multiply critical path. Walking-clear resets (one
  address per cycle, `CLR_ALL`/`CLR_ID`/`CLR_ANC`) rather than a
  single-cycle array reset, again because block RAM has no per-word
  async reset.
- **`nlms_gain_div_q23.sv`** / **`udiv64_seq.sv`** -- the core's
  normalized-step-size division (`mu / (epsilon + power)`): a 64-cycle
  sequential restoring-division engine (`udiv64_seq`), wrapped with the
  Q1.23 numerator/denominator shifting and a power floor
  (`nlms_gain_div_q23`).
- **`fxlms_core_arbiter.sv`** -- the mode mux described in §3.1: a
  single `always_comb` case statement selecting which wrapper's request
  bundle reaches the one `anc_fxlms_24k_bram` instance, keyed off a
  2-bit `mode`.
- **`fxlms_live_stream.sv`** -- the live-I2S wrapper: paced by the
  `audio_clk` domain's LRCLK cadence rather than DMA, crossing into
  `pl_clk` (where the shared core lives) through two `audio_cdc_fifo`
  instances (`adc_cdc`, `dac_cdc`). Also owns the online secondary-path
  identification session sequencing (PRNG probe generation,
  `id_completed` counting) and an optional diagnostic AXI-Stream tap
  (currently unread -- `m_tready` tied high, per its own
  drop-and-count-under-backpressure design) that a later stretch goal
  could pipe onto the WAV record DMA path for simultaneous live-ANC +
  background recording.
- **`fxlms_closed_loop_stream.sv`** -- the Phase 4 wrapper: submits
  `x[n]`/`d[n]`, waits for `secondary_path_fir` to turn the core's own
  `y[n]` into a real `e[n]` (closing the loop digitally instead of
  replaying a precomputed residual), and presents the result as one
  AXI-Stream beat.
- **`secondary_path_fir.sv`** -- Phase 4's digital-plant model: a
  smaller sibling of `anc_fxlms_24k_bram` (one shared registered
  multiply lane, one dot product, same BRAM-registered-read pipelining
  discipline) computing `e[n] = sat24(d[n] - dot(s_coef, y_hist))`.
- **`axil_phase4_bridge.sv`** -- adapts `fxlms_closed_loop_stream`'s
  AXI-Stream slave/master ports to plain polled registers
  (`CW_P4_X_IN`/`CW_P4_D_IN`/`CW_P4_SAMPLE_COMMIT` in,
  `SW_P4_Y_OUT`/`SW_P4_E_OUT`/`SW_P4_RESULT_COUNT` out) -- Phase 4
  doesn't need real-time audio-rate delivery, so one beat per
  software-triggered doorbell is sufficient and avoids needing a second
  DMA channel just for test-vector submission.

### 5.5 Output stage and diagnostics

- **`audio_output_stage.sv`** -- gain (with slew-rate ramping),
  limiter, and mute, sitting between the FxLMS/loopback output and the
  DAC. `mute`/`force_mute` are combinational on the final output mux
  (not folded into the registered per-sample update) so a fault forces
  digital zero immediately, not on the next sample boundary.
- **`audio_fault_monitor.sv`** -- a sticky fault latch: clock-unlock,
  FIFO fault, a stalled ANC sample (frame or processing timeout), or a
  software watchdog lapse, OR'd into one `force_mute` condition.
- **`peak_meter.sv`** -- free-running peak-|sample| tracker, one
  instance each for ADC input and DAC output, surfaced at
  `SW_ADC_PEAK`/`SW_DAC_PEAK`.

## 6. Vivado / KR260 build flow

All scripts referenced below live in `kr260_dma/fpga/`. Vivado 2024.2,
board files from `kr260-vitis-platforms`
(`/data/xgspon/ns3/kria-vitis-platforms/kr260/platforms/vivado/
board_files`, set via `set_param board.repoPaths` at the top of every
script). Target part `xck26-sfvc784-2LV-c` (the Kria K26 SOM's Zynq
UltraScale+ ZU5EV).

### 6.1 Package the register file as a real IP (`package_axil_regs.tcl`)

Xilinx's device-tree-generator (DTG/zocl) flow only emits a device-tree
node for a recognized Block Design peripheral with a real IP-XACT
address map -- a plain external-port RTL module is completely invisible
to it. `kr260_axil_regs.sv` is therefore packaged as a Vivado IP-XACT
component (`ipx::package_project`, vendor `user.org`) rather than
instantiated as raw RTL inside the BD. `package_project`'s automatic bus
interface inference correctly recognizes the AXI4-Lite ports; two of the
module's *plain scalar* outputs whose names happen to contain the
substring "reset" (`dma_sw_reset`, `wav_fabric_reset`) get
false-positived as bus interfaces and are explicitly removed
(`ipx::remove_bus_interface`). Re-run any time `kr260_axil_regs.sv`
changes, followed by `upgrade_ip` on any BD that references the older
packaged version.

### 6.2 Clone the base project, extend the BD, add RTL sources (`create_axil_dma_project.tcl`)

One script drives all three steps in one run, in this order:

1. **Clone.** Rather than build the Block Design from scratch, this
   design clones the already-validated `kr260_axil` project
   (`save_project_as`) so the PS configuration, clock wizard, register
   IP instance, and generated device-tree-visible AXI-Lite peripheral
   all keep the same addresses and UIO contract.
2. **`source extend_bd_axil_dma.tcl`** -- extends the cloned Block
   Design:
   1. `update_ip_catalog -rebuild` + `upgrade_ip` on the cloned
      `kr260_axil_regs_0` cell -- required *before* any other BD edit,
      since the clone still references the catalog version current when
      `kr260_axil`'s own BD was last saved, and §6.1's repackaging has
      since moved that forward.
   2. Enable `PSU__USE__S_AXI_GP2`/`PSU__USE__M_AXI_GP1` on the PS
      (additional AXI ports needed for `axi_dma`).
   3. Create `axi_dma_0` (Xilinx `axi_dma:7.1`, simple/non-SG mode
      `c_include_sg=0`, 64-bit data width both directions,
      data-realignment engine disabled on both channels
      `c_include_{mm2s,s2mm}_dre=0` -- the RTL ties both `tkeep` outputs
      to `8'hFF` to match, §5.1).
   4. `apply_bd_automation` three times: `axi_dma_0/S_AXI_LITE` onto
      `M_AXI_HPM1_FPD` (its own control-register access, confirmed free
      of conflict with the existing `M_AXI_HPM0_LPD` register-bank
      path), and both `M_AXI_MM2S`/`M_AXI_S2MM` onto `S_AXI_HP0_FPD`
      (DDR access, through an auto-inserted `axi_smc` with two
      independent slave ports -- see §2.1's diagram and the
      write-channel-specific DMA hang investigated in
      `docs/kr260_axil_live_anc_port.md` §11).
   5. `make_bd_intf_pins_external` on `M_AXIS_MM2S`/`S_AXIS_S2MM` so
      `kr260_axil_dma_top.sv` can wire them directly to
      `i2s_playback_stream`/`i2s_record_stream`.
3. **`source add_sources_axil_dma.tcl`** -- adds every file in §5
   (except `kr260_axil_regs.sv`, which enters through the packaged IP
   catalog, not as a loose source file) to the project, sets
   `kr260_axil_dma_top` as the top module, and swaps in
   `kr260_axil_dma.xdc` (pin constraints: the 25 MHz oscillator on pin
   C3, Pmod I2S2 on PMOD1, `fan_en_b`) in place of the cloned project's
   old constraints file.
4. Regenerate BD outputs and the top-level wrapper
   (`generate_target all` / `make_wrapper -top`).

### 6.3 Widen/add register-bank ports (`add_wav_ports_axil_dma.tcl`)

Run as a separate, later step, after §6.2 has already completed once.
By this point §6.1 has repackaged `kr260_axil_regs` with a widened
`mode` port and new WAV ports, so the BD's own external ports need
updating to match: `upgrade_ip` again, then re-externalize `mode`
(3 bits now) and externalize the five new WAV/fault ports. One genuine
Vivado quirk documented inline in this script: `make_bd_pins_external`
can silently no-op on a pin whose net still carries state from a
previously deleted, narrower external port -- fixed by explicitly
deleting that *net* (not just the old port object) before
re-externalizing. `generate_target all` is run again at the end, since
BD edits made after §6.2's `generate_target`/`make_wrapper` pass
otherwise leave stale wrapper/synthesis Verilog behind (confirmed on a
real build: synthesis failed with a missing `mode` port connection
until this re-run was added).

### 6.4 Build (`build_axil_dma.tcl`)

Straight-line `reset_run`/`launch_runs`/`wait_on_run` for `synth_1` then
`impl_1 -to_step write_bitstream`, checking `PROGRESS == "100%"` after
each (anything else logs `SYNTH_FAILED`/`IMPL_FAILED` and exits
non-zero -- these strings, and `SYNTH_OK`/`IMPL_OK`/
`BUILD_AXIL_DMA_DONE`, are the log markers operator scripts grep for).
`write_hw_platform -fixed -include_bit` exports the final `.xsa`
(bitstream + hardware description), the input the device-tree generation
step below consumes.

The REC2 update uses `build_axil_dma_record.tcl`, which resolves paths
relative to the script (or an optional isolated FPGA-tree argument), uses
the installed Vivado board store, upgrades the register IP, exports
`wav_record_frames`, and regenerates the BD before synthesis. It disables
stale incremental checkpoints, builds the binary, checks setup/hold slack,
and exports an XSA. The register IP revision is 2. The address windows and
peripherals are unchanged, so the existing DTBO and shell JSON remain valid.

### 6.5 Device tree generation

`kr260_dma/fpga/dts_gen_axil_dma/gen_dt.tcl`, run via `xsct`: creates a
DTG platform from the `.xsa`, generates a device-tree-overlay domain
(`bsp config dt_overlay true`, `bsp config dt_zocl true`), and emits
`pl.dtsi`. XSCT's auto-generated nodes for `axi_dma_0` and
`kr260_axil_regs_0` carry Xilinx-specific `compatible` strings
(`xlnx,axi-dma-7.1`, a placeholder `xlnx,kr260-axil-regs-1.0`) that the
mainline `xilinx_dma`/no-driver path would otherwise try to bind to --
both are hand-patched to `compatible = "generic-uio"` (stripping
clock/channel properties DTG added) so Linux's generic UIO driver claims
them instead, exposing plain `/dev/uioN` nodes with no kernel driver in
the data path. This patch does not survive a re-run of `gen_dt.tcl` (XSCT
regenerates `pl.dtsi` from scratch every time) and must be reapplied
after every regeneration. Compiled with `dtc -@ -O dtb -i . pl.dtsi -o
pl.dtbo`.

### 6.6 App bundle and deployment

Three files make up a deployable `xmutil loadapp` bundle, assembled in
`kr260_dma/fpga/app_axil_dma/`:
`kr260_axil_dma_top.bit.bin` (from `kr260_axil_dma.runs/impl_1/`,
`BIN_FILE` output enabled via `STEPS.WRITE_BITSTREAM.ARGS.BIN_FILE` in
`build_axil_dma.tcl`), `kr260_axil_dma_top.dtbo` (§6.5's compiled
overlay), and a `shell.json` (`{"shell_type": "XRT_FLAT", "num_slots":
"1"}`). Copied to `/lib/firmware/xilinx/kr260_axil_dma/` on the board and
loaded with `sudo xmutil loadapp kr260_axil_dma`. Full operator
instructions, including the merged `kr260_anc_tool` CLI and its
convenience scripts, are in `lab/guides/RUNBOOK.md` section 7 and
`lab/scripts/board_scripts/`.

## 7. Files present in the repo but not part of this design

`kr260_dma/fpga/rtl/` also contains RTL from this project's earlier,
separately-deployed designs, kept for reference/history rather than
reused here:

- **`kr260_top.sv`** -- *not* the original `axi_mcdma`-based design
  (see below); this is the standalone **`kr260_audio`** design's own
  top-level, the direct architectural sibling for the WAV path:
  `axi_dma` + UIO-driven WAV record/playback, control/status via a
  plain `axi_gpio` rather than `kr260_axil_regs.sv`. Its own header
  comment documents that it superseded an *even earlier* `axi_mcdma` +
  custom-kernel-module design. Everything in this report's §5.1-§5.3
  I2S-front-end/CDC/reset-controller RTL (`i2s_rx`/`i2s_tx`/
  `audio_clk_gen`/`audio_cdc_fifo`/`i2s_record_stream`/
  `i2s_playback_stream`/`audio_dac_cdc_upsample`/`dma_reset_ctrl`) is
  shared verbatim with it.
- **`kr260_axil_top.sv`** -- `kr260_axil`, this design's direct
  predecessor -- everything in §2.2's ANC/loopback/Phase4 path is
  reused from it verbatim.
- **`kr260_fxlms_top.sv`**/**`kr260_fxlms_regs_bridge.sv`** --
  `kr260_fxlms`, the `axi_bram_ctrl`-based register approach that
  motivated `kr260_axil_regs.sv`'s AXI4-Lite redesign (see that file's
  own header comment).
- **`kr260_audio_ctrl_regs.sv`**, **`axis_mcdma_channel_split.sv`**,
  **`i2s2_axis_engine.sv`** -- genuinely orphaned: no top-level file
  anywhere in `rtl/` instantiates any of these three today. They
  survive only as historical artifacts, referenced solely in other
  files' comments (`kr260_top.sv`'s and `kr260_fxlms_regs_bridge.sv`'s
  headers describe `kr260_audio_ctrl_regs.sv` hand-written AXI4-Lite
  control block hanging the whole bus fabric on real hardware, later
  replaced by `axi_gpio`; `axis_mcdma_channel_split.sv`/
  `i2s2_axis_engine.sv` are from the still-earlier `axi_mcdma`-based
  design `kr260_top.sv`'s own header refers to, whose top-level RTL no
  longer exists as a separate file in this repo).

## 8. Verification

Summary only -- full results and the hardware-bring-up bug list are in
`docs/kr260_axil_live_anc_port.md` section 11. `phase4`: bit-exact,
0/48000 mismatches. Live ADC->DAC loopback: `adc_peak_q23` exactly equals
`dac_peak_q23` on every poll. WAV `play`/`record`/`wav-loopback`: all
verified working on real hardware, after two `kr260_anc_tool.c` bugs
found and fixed post-deployment -- `play` was unconditionally silenced
because `wav_enter()` never cleared the mute bit `audio_output_stage`'s
DAC-source mux gates on (a genuine Stage C regression, since the
mute-gated output stage doesn't exist in `kr260_audio`'s own tool at
all), and `cmd_play`'s per-chunk `axi_dma` core reset stalled the tiny
playback FIFO at every chunk boundary (pre-existing in
`kr260_audio_tool.c` too, not Stage-C-specific). See
`docs/kr260_axil_live_anc_port.md` section 11 for the full writeup.
`report_utilization`: ~9.6% LUT, ~5.9% BRAM tiles on the XCK26 --
comfortable headroom.


REC2 candidate verification (2026-09-30): packet/stall, legacy record,
playback, DAC CDC, and register tests passed with Verilator. Vivado 2024.2
completed with setup/hold slack 1.266/0.010 ns. The placed design uses
11,139 LUTs (9.51%) and 14.5 BRAM tiles (10.07%). The aarch64 tool compile
and old-image rejection passed. The new bitstream is staged separately in
`app_axil_dma_rec2/`. On 2026-10-01 it was deployed to 192.168.1.138 as
`kr260_axil_dma_rec2`. Selftest and bit-exact Phase4 passed. Recording at
1/256/513/48000/720000 frames, ten 50 ms process pauses, a 400 ms pause
across the capture end, low-gain loopback, playback and WAV loopback passed.
Recording overflow stayed zero. Two 30-second live-record attempts failed
with `live_faults=0x4`, so full live-ANC acceptance failed and the previous
normal app/tool were retained. Use the matching tool in
`~/kr260_axil_dma/rec2_test/`. The known playback sticky underflow was also
observed after WAV playback. See `lab/results/2026-09-30_fifo_fix/validation.json`
and the saved logs for the exact results.
