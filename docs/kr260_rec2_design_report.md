# KR260 REC2 FPGA design and software report

This report describes the latest combined KR260 image, **`kr260_axil_dma_rec2`**,
as built from the current repository sources. It extends the earlier
[`kr260_axil_dma` design report](kr260_axil_dma_design_report.md) with the REC2
recording interface and an operator-oriented software inventory. The deployed
image is [`app_axil_dma_rec2/kr260_axil_dma_top.bit.bin`](../kr260_dma/fpga/app_axil_dma_rec2/kr260_axil_dma_top.bit.bin), SHA-256
`6d57a94b8dabd7705212740bdc2f1d1761bb33253d73737ce60f32c605666858`.
Its matching hardware export is `kr260_axil_dma_rec2_top.xsa`. Build entry
point: [`build_axil_dma_record.tcl`](../kr260_dma/fpga/build_axil_dma_record.tcl).
The design targets the KR260 K26 SOM (`xck26-sfvc784-2LV-c`) and one Pmod
I2S2 on PMOD1.

## 1. System architecture

The Linux A53 controls two UIO-mapped PL blocks: `kr260_axil_regs` for
mode, gain, status, and coefficients; and `axi_dma_0` for DDR-backed WAV
playback/recording. The core processes signed 24-bit Q1.23 samples at a
nominal 24 kHz ADC rate. The one FxLMS core is shared by live ANC and the
Phase 4 digital regression. Mode 4 selects WAV playback and idles that core.
Raw ADC recording can run concurrently with live ANC; it does not take the
core's processing slot.

```mermaid
flowchart LR
  subgraph PS[KR260 processing system and DDR]
    SW[Linux A53<br/>kr260_anc_tool]
    DDR[(DDR via u-dma-buf)]
  end
  subgraph BD[Vivado block design kria_axil_kit]
    REG[kr260_axil_regs<br/>AXI4-Lite register IP]
    DMA[axi_dma_0<br/>64-bit MM2S and S2MM]
  end
  subgraph RX[Audio RX clock domain]
    ADC[Pmod I2S2 ADC] --> IRX[i2s_rx]
    IRX --> RAW[raw stereo Q1.23]
    RAW --> REC[i2s_record_stream<br/>4096-frame CDC FIFO<br/>256-frame packets and finite limit]
    RAW --> GAIN[channel select and<br/>Q16.16 input gains]
  end
  subgraph PL[PL processing clock domain about 100 MHz]
    LIVE[fxlms_live_stream<br/>ADC and DAC CDC FIFOs]
    P4[axil_phase4_bridge<br/>fxlms_closed_loop_stream<br/>secondary_path_fir]
    ARB[fxlms_core_arbiter]
    CORE[anc_fxlms_24k_bram<br/>750 path taps, 1050 control taps]
    PLAY[i2s_playback_stream]
  end
  subgraph TX[Audio output clock domains]
    OUT[audio_output_stage<br/>gain, ramp, limiter, mute]
    MUX[ANC or WAV source mux]
    UPS[audio_dac_cdc_upsample<br/>24 to 48 kHz hold]
    ITX[i2s_tx] --> DAC[Pmod I2S2 DAC]
  end
  SW <-->|AXI4-Lite via PS HPM ports| REG
  SW <-->|DMA controls via UIO| DMA
  DMA <-->|AXI memory via PS HP port| DDR
  REG -->|mode, gains, control, shat| GAIN
  REG -->|Phase 4 vectors and plant coefficients| P4
  REG -->|record frame limit and enable| REC
  GAIN --> LIVE --> ARB
  P4 --> ARB --> CORE --> LIVE
  CORE --> P4
  LIVE --> OUT --> MUX
  REC -->|64-bit AXI4-Stream S2MM| DMA
  DMA -->|64-bit AXI4-Stream MM2S| PLAY --> MUX
  MUX --> UPS --> ITX
```

The top-level package pins are `clk_25m`, `fan_en_b`, ADC
`mclk/lrclk/bclk/sdata`, and DAC `mclk/lrclk/bclk/sdata`. The clock wizard
produces an approximately 24.576 MHz RX audio clock and approximately
49.152 MHz TX audio clock. `audio_clk_gen` derives serial clocks and
frame-position enables. Gray-pointer `audio_cdc_fifo` instances cross
between these audio domains and the PL clock. The recording path exports
an AXI4-Stream master to the DMA S2MM channel; the playback path accepts
the DMA MM2S stream. Both use 64-bit beats and `TVALID/TREADY/TLAST`.

### Live, identification, digital test, and WAV flows

| Mode / command | Input and processing | Output |
| --- | --- | --- |
| `identify` in mode 2 | Internal probe sent to DAC; ADC right returns the secondary-path response; core updates 750 `shat` taps | `shat.hex`, probe/status counters |
| `live` / `live-record` in mode 2 | ADC left is reference, ADC right is error; independent Q16.16 gains precede the shared FxLMS core | Mono antinoise duplicated to DAC L/R; `live-record` also stores both **raw** ADC channels and ANC markers |
| `phase4` in mode 1 | Polled `x,d` vectors; internal 750-tap `secondary_path_fir` supplies the digital error response | Polled bit-exact `y,e` results; no acoustic path |
| `play`, `record`, `wav-loopback` in mode 4 | 64-bit DMA beat per stereo frame; playback/record use independent CDC FIFOs | 24 kHz WAVs; FxLMS core structurally idle in mode 4 |
| `loopback` | Select ADC reference or error channel and bypass FxLMS | Direct ADC-to-DAC diagnostic through output stage |

REC2 changed the capture transport. Its 4096-frame FIFO holds about
170.7 ms at 24 kHz. `TLAST` occurs every 256 frames and on the final
partial packet. Software writes `CW_RECORD_FRAMES` before enabling capture;
the audio-domain frame counter stops accepting samples exactly at that
limit, even if Linux is delayed. A dropped sample still counts toward the
limit and sets overflow, so a damaged capture is rejected. Each 64-bit
record beat stores left Q1.23 in bits `[23:0]`, an ANC-on marker in bit
`24`, and right Q1.23 in bits `[55:32]`. The two WAVs omit the marker;
`live-record` writes its start/end frame indices to a separate text file.

### Registers and failure behavior

The software-visible version is `0x46584c31` (`FXL1`). Key control words
are mode `0x68`, output gain `0x10` (signed Q1.23), WAV control `0x94`,
reference/error input gains `0x98/0x9c` (unsigned Q16.16), and REC2 frame
limit `0xa4`. Key status words are audio status `0x44`, live faults
`0x4c`, ADC/DAC peaks `0x50/0x54`, and REC2 capability `0xa0` (must read
`0x52454332`). The full map is in
[`kr260_axil_regs.sv`](../kr260_dma/fpga/rtl/kr260_axil_regs.sv) and the
[earlier design report](kr260_axil_dma_design_report.md#4-register-map-summary).
`audio_fault_monitor` makes clock loss, FIFO faults, frame/process timeout,
and watchdog timeout sticky and forces DAC mute. `live_faults=0x4` merges
frame and processing timeout, so it cannot identify which one occurred by
itself. Capture overflow and missing/fragmented ANC markers invalidate a
`live-record` result. The current tool checks `SW_RECORD_CAPS` and rejects
the older combined bitstream for recording commands.

## 2. RTL file inventory and interfaces

The following files are the REC2 build's hand-written RTL. Unless a row
says otherwise, the file lives under `kr260_dma/fpga/rtl/`. The register
IP is also packaged at `kr260_dma/fpga/ip_repo/kr260_axil_regs/src/` for
Vivado's block design; that packaged copy is part of the build interface
and must match the register source. Port names below identify interface
groups; see the modules for complete declarations and widths.

| RTL file | Main interface | Function |
| --- | --- | --- |
| `kr260_axil_dma_top.sv` | Board 25 MHz/Pmod I2S pins; BD scalar control/status; 64-bit DMA MM2S/S2MM AXIS | System integration, mode mux, input channel swap/invert and Q16.16 gain, raw record tap, DAC source selection, reset and fault synchronization. Instantiates all datapaths. |
| `kr260_axil_regs.sv` | AXI4-Lite `ACLK/ARESETN`, `AW/W/B/AR/R`; scalar config/status and coefficient ports | PS-visible register bank. Exposes mode, gain, WAV enable/frame limit, shat and digital-plant loading, Phase 4 stimulus/results, peaks, faults, `REC2` capability. |
| `fxlms_pkg.sv` | Imported Q1.23 type/functions; no physical ports | Shared saturating fixed-point arithmetic definitions. |
| `dma_reset_ctrl.sv` | Clock/base reset, software reset; synchronized `dma_resetn` | Immediate reset assertion and four-stage release; instantiated for the shared core and WAV fabric. |
| `audio_clk_gen.sv` | Audio clock/reset; `mclk`, `bclk`, `lrclk`, edge enables, bit position | Generates I2S framing in RX and TX clock domains. |
| `i2s_rx.sv` | ADC serial `sdata` plus frame clocks/enables; signed stereo samples and `frame_valid` | Deserializes one stereo ADC frame into 24-bit Q1.23 left/right samples. |
| `i2s_tx.sv` | Signed stereo samples plus frame clocks/enables; DAC serial `sdata` | Serializes the selected DAC sample pair in I2S format. |
| `audio_cdc_fifo.sv` | Parameterized write/read clocks, data, enable/full/empty/valid/faults | Dual-clock Gray-pointer FIFO. REC2 recording uses `RESET_READ_DATA=0` to infer block RAM; pointers and valid state still reset. |
| `i2s_record_stream.sv` | Audio-domain raw L/R, `sample_valid`, ANC marker; PL `enable/frame_limit`; 64-bit AXIS `m_*` | Packs raw stereo frames and marker, crosses to PL clock, emits 256-frame S2MM packets and final partial packet, stops at exact frame limit. REC2 instantiates `PACKET_FRAMES=256`, `FIFO_DEPTH_LOG2=12`, `FINITE_CAPTURE=1`. |
| `i2s_playback_stream.sv` | PL 64-bit AXIS `s_*`; audio-domain stereo samples/frame tick; FIFO faults | Crosses MM2S WAV samples into the audio domain, holds the last sample at an empty frame boundary. |
| `audio_dac_cdc_upsample.sv` | RX-domain stereo sample/valid; TX-domain frame tick and stereo sample | Crosses DAC data to the 2× frame-rate TX domain and holds each RX sample across two TX frames. |
| `fxlms_core_arbiter.sv` | Mode and per-wrapper `sample_tick/start_anc/x/err`; shat load/read; shared `y/valid/idle` | Selects the active live or Phase 4 request for one `anc_fxlms_24k_bram` instance; broadcasts its response. WAV mode sends no processing request. |
| `fxlms_live_stream.sv` | Audio-domain ADC L/R/valid and DAC command; PL-domain core request/response, ID enable, optional tap/status | Bridges audio samples to the core, sequences online identification and probe generation, and returns live output to the audio domain. |
| `anc_fxlms_24k_bram.sv` | `sample_tick`, `x/err`, `start_id/start_anc`, probe/mic, shat load/read; `y/valid/idle` | 24-bit FxLMS/NLMS engine. Maintains 750-tap secondary-path estimate and 1050-tap controller/history in inferred BRAM; uses pipelined MACs and walking-clear reset. |
| `nlms_gain_div_q23.sv` | Q1.23 numerator/power request; gain/result-valid | Floors power and prepares normalized NLMS update division for the core. |
| `udiv64_seq.sv` | 64-bit dividend/divisor start; quotient/done | Sequential unsigned divider used by normalized gain computation. |
| `fxlms_closed_loop_stream.sv` | Phase 4 AXIS `x,d` input and `y,e` output; shared-core and plant request/response | Digital closed-loop state machine used for bit-exact regression. |
| `secondary_path_fir.sv` | Plant coefficient load; `y,d` request and `e/valid` response | BRAM-backed 750-tap synthetic secondary path for Phase 4; computes digital residual error. |
| `axil_phase4_bridge.sv` | Polled `x,d/sample_commit`, `y,e/result_count`; 64-bit AXIS in/out | Converts one AXI-Lite doorbell into one Phase 4 AXIS transaction and exposes the result to software. |
| `audio_output_stage.sv` | Mono `y/valid`; signed Q1.23 gain, ramp, limiter, mute/fault; stereo DAC samples | Applies output controls, saturates/limits, and duplicates antinoise to both DAC channels. |
| `audio_fault_monitor.sv` | Clock/frame/core/FIFO/watchdog observations; 4-bit `faults` | Latches clock, FIFO, timeout, and watchdog faults; timeout bit 2 covers both missing frames and overlong processing. |
| `peak_meter.sv` | Signed sample/valid; peak magnitude | Tracks reference ADC and DAC peak magnitudes for status. |

Vivado generated blocks are also essential: `kria_axil_kit` contains the
Zynq PS, AXI interconnect, `axi_dma_0`, and packaged register IP;
`clk_wiz_audio` makes the audio clocks. They are generated/configured in
the `.bd`, `.xci`, and IP repository, rather than in a standalone RTL file.
The source-tree modules `kr260_top.sv`, `kr260_axil_top.sv`, and
`kr260_fxlms_top.sv` are earlier designs and are **not** REC2 top modules.
Similarly, `axis_cdc_fifo.sv`, `axis_mcdma_channel_split.sv`,
`i2s2_axis_engine.sv`, `kr260_audio_ctrl_regs.sv`, and
`kr260_fxlms_regs_bridge.sv` belong to earlier or unused paths.

## 3. Build, deployment, and verification artifacts

| File/group | Purpose |
| --- | --- |
| `kr260_dma/fpga/build_axil_dma_record.tcl` | Opens combined Vivado project, upgrades packaged register IP, exports the REC2 `wav_record_frames` BD port, regenerates, synthesizes, implements, checks setup/hold timing, exports XSA. |
| `kr260_dma/fpga/kr260_axil_dma.xdc` | 25 MHz oscillator, PMOD1 I2S, fan pin constraints. |
| `kr260_dma/fpga/app_axil_dma_rec2/` | Deployable `kr260_axil_dma_top.bit.bin`, matching `.dtbo`, and `shell.json`. Install together under `/lib/firmware/xilinx/kr260_axil_dma_rec2/`. |
| `kr260_dma/fpga/kr260_axil_dma_rec2_top.xsa` | Hardware handoff containing the built design. |
| `kr260_dma/fpga/sim/run_units.sh`, `tb/` | Audio transport, record packet/stall, playback, DAC CDC, and register tests; `tb_i2s_record_packets` includes partial packets and overflow behavior. |
| `lab/results/2026-09-30_fifo_fix/` | Build manifest, timing/utilization reports, simulation logs, aarch64 build and board validation logs. |

The 2026-09-30 REC2 build passed reported setup/hold slack of 1.266/0.010
ns and the packet/stall tests. On `192.168.1.138` it passed selftest,
Phase 4, recording at several lengths including 30 seconds, and WAV
transport tests, but some `live-record` attempts faulted. On
`192.168.2.224` the image was deployed on 2026-10-02 as a separate app;
selftest, a 513-frame recording with zero overflow, and Phase 4 passed
with 0/48,000 Y/E mismatches. A host-only electrical ANC rerun on that
board had one `live_faults=0x4` failure and one completed capture whose
ADC inputs lacked the intended 300 Hz tone, so neither is a valid ANC
attenuation result. See `lab/results/2026-10-02_host_cable_tone_rec2*/`.
The 440 Hz acoustic trial on `192.168.1.138` completed with 2.66 dB
tone reduction but increased overall error RMS by 0.17 dB and clipped
six raw samples; it is not a full acoustic acceptance pass. See
[`difference_investigation/README.md`](../lab/results/2026-10-01_154021_440hz_acoustic_anc_rec2/difference_investigation/README.md).

## 4. Software inventory and usage

### Current board CLI: `kr260_anc_tool.c`

[`kr260_anc_tool.c`](../kr260_dma/sw/kr260_anc_tool.c) is the one CLI for
the REC2 image. Compile it **on the aarch64 board**:

```bash
gcc -O2 -Wall -Wextra -o kr260_anc_tool kr260_anc_tool.c -lm -lpthread
```

For the deployed `192.168.2.224` setup, the built executable is
`~/kr260_axil_dma/rec2_deploy_20261002/kr260_anc_tool` and the observed
mapping is register `/dev/uio6`, DMA `/dev/uio5`. Recheck
`/sys/class/uio/uio*/name` after any app load. The examples below assume
an interactive board shell in that directory and use `T=./kr260_anc_tool`;
for unattended SSH, feed the password through `sudo -S -p ''` as shown in
[`RUNBOOK.md`](../lab/guides/RUNBOOK.md). Load `u-dma-buf` before DMA
commands if `/dev/udmabuf0` is absent.

```bash
cd ~/kr260_axil_dma/rec2_deploy_20261002
T=./kr260_anc_tool
REG=/dev/uio6
DMA=/dev/uio5
sudo "$T" status -r "$REG" -u "$DMA"       # expect record_caps=0x52454332
sudo "$T" selftest -r "$REG" -u "$DMA"     # expect SELFTEST_PASS
sudo "$T" clock-check -r "$REG" -u "$DMA"
```

| Command | Purpose and example (append `-r "$REG" -u "$DMA"`) |
| --- | --- |
| `version-loop` / `monitor` | Repeated register-read stress test or active peak/fault polling: `sudo "$T" version-loop 5000`; `sudo "$T" monitor -t 5`. |
| `identify` | Play internal probe, learn 750 `shat` taps, save hex: `sudo "$T" identify -t 30 -o shat.hex -g 2097152 --ref-gain 0.5 --err-gain 0.5`. Require advancing `id_completed`, nonzero DAC peak, zero fault; validate the physical path independently. |
| `load-shat` | Load saved coefficients without running audio: `sudo "$T" load-shat -s shat.hex`. A later `live` call performs its own reset and must use `-s` to reload them. |
| `live` | Run real-time ANC with identified path: `sudo "$T" live -t 12 -s shat.hex -g -2097152 --ref-gain 0.5 --err-gain 0.5`. Signed output polarity/gain is setup-specific; the example reflects the documented acoustic experiment. |
| `live-record` | Record three seconds off, `-t` seconds on, three seconds off while ANC runs: `sudo "$T" live-record -t 12 -s shat.hex -o trial01 -g -2097152 --ref-gain 0.5 --err-gain 0.5`. Produces `trial01_left.wav`, `_right.wav`, `_markers.txt`; rejects overflow, clock/fault, and broken markers. |
| `loopback` | Bypass the FxLMS core and send ADC to DAC: `sudo "$T" loopback -t 2 -g 83886`; add `-E` for error ADC. Use low gain in a physical feedback setup. |
| `phase4` | Submit MATLAB vectors and compare each digital `y,e`: `sudo "$T" phase4 -k phase4_data/shat_final_q23_hex.txt -p phase4_data/s_true_q23_int.txt -x phase4_data/x_q23_int.txt -d phase4_data/d_q23_int.txt -y phase4_data/y_q23_int.txt -e phase4_data/e_q23_int.txt`. PASS means zero mismatches; this is not an acoustic attenuation measurement. |
| `play` | Play a 24 kHz mono/stereo 16/24-bit PCM WAV from DDR: `sudo "$T" play -i tone.wav -V 50`. `-V` is software volume percent. |
| `record` | Capture a finite number of raw ADC frames: `sudo "$T" record -n 24000 -B 24 -o capture`. Produces `capture_left.wav` and `_right.wav`; 24,000 frames is one second. |
| `wav-loopback` | Play and record together for DAC→ADC path testing: `sudo "$T" wav-loopback -i tone.wav -o roundtrip -B 24 -T 300`. Different from the live `loopback` bypass command. |

The table omits the common `-r/-u` suffix for readability. Use it on
every command on a board whose mapping was checked explicitly. Input
gains `--ref-gain`/`--err-gain` are 0–16 Q16.16 values and affect ANC
processing, not raw record WAVs. `-g` is signed Q1.23; `4194304` is
+0.5 and `-2097152` is -0.25. `-l` sets a limiter threshold and `-R`
sets an output ramp step for live/loopback commands. Recording commands
require the REC2 capability word and a correctly built `u-dma-buf` buffer.

### Board wrappers, host tools, and analysis

| Software | Usage and scope |
| --- | --- |
| `lab/scripts/board_scripts/scripts/find_uio.sh` | Emits current `REG_UIO`/`DMA_UIO` variables; run `eval "$(scripts/find_uio.sh)"` inside a deployed board bundle. |
| `quickcheck.sh`, `anc_preflight.sh`, `anc_monitor.sh`, `cal_monitor.sh` | Status/selftest/clock/peak checks. Example: `scripts/quickcheck.sh`; `scripts/cal_monitor.sh 5` prints peak percent and dBFS. |
| `anc_identify.sh`, `anc_live.sh`, `anc_run.sh`, `cal_live.sh` | Interactive identification and live sequences, with saved `shat`. Example: `scripts/anc_identify.sh 30`; `scripts/anc_live.sh 12 shat/latest.hex -- -g 2097152`. These wrappers assume the tool at the bundle root. |
| `wav_play.sh`, `wav_record.sh`, `wav_loopback.sh` | UIO-detecting wrappers for the three WAV commands. Example: `scripts/wav_record.sh -n 24000 -B 24 -o capture`. |
| `run_regression.sh` | Bundle-root selftest, Phase 4, loopback and WAV checks: `scripts/run_regression.sh`. Needs its expected tone and vector files. |
| `load_app.sh` | Installs/loads **the older** `kr260_axil_dma` bundle from its expected `app/`; it is not a REC2 deployment script. For REC2, install the three `app_axil_dma_rec2/` files into `/lib/firmware/xilinx/kr260_axil_dma_rec2/` and run `sudo xmutil loadapp kr260_axil_dma_rec2`. |
| `lab/scripts/host_scripts/repeat_cable_tone_anc.py` | 300 Hz host electrical-loop identification and `live-record`. Example: `KR260_SSH_PASSWORD=... python3 .../repeat_cable_tone_anc.py --tool /home/ubuntu/kr260_axil_dma/rec2_deploy_20261002/kr260_anc_tool --out trial_dir`. Requires actual host stereo out→ADC and DAC→host in cabling; a completed script with near-zero 300 Hz baseline is invalid. |
| `lab/scripts/host_scripts/plot_cable_tone_anc.py` | Plot recorded raw RMS, tone amplitude, and spectrum: `python3 .../plot_cable_tone_anc.py --directory trial_dir`. Requires WAVs and markers from a valid `live-record`. |
| `lab/scripts/host_scripts/run_pattern1_tone.py` | Starts board `record`, then plays a host tone WAV for offline acoustic study. It assumes a board bundle with the wrapper scripts and must be pointed at the current board directory. |
| `matlab/gen_fxlms_online_path_id_bittrue_fs_fixed_v2.m` | Generates Phase 4 Q1.23 reference vectors and shat fixtures. |
| `matlab/gen_calibration_wav.m`, `gen_hwtest_tone_wav.m` | Generate host-injected calibration stereo WAVs and an acoustic test tone. Example from MATLAB: `gen_hwtest_tone_wav('capture_tone.wav', 1000, 15, 0.25)`. |
| `matlab/load_wav_q23.m`, `load_shat_hex.m`, `analyze_hwtest_pattern1_tone.m`, `phase5_live_reference.m` | Load board PCM/coefficients, analyze a recorded reference/error tone, and run the fixed-point live reference model. Example: `analyze_hwtest_pattern1_tone('capture', 'shat.hex', 1000)`. |
| `matlab/analyze_acoustic_anc_trial.m`, `investigate_acoustic_anc_difference.m`, `compare_measured_acoustic_path.m` | Analyze a live acoustic capture, replay controller behavior, and compare saved shat against a measured physical-path gain. See the 440 Hz trial's analysis folder for invocation and limits. |

The board wrapper scripts in the repository predate REC2 and assume a
generic `~/kr260_axil_dma/` bundle. On a REC2 deployment use them only
after placing the matching REC2 binary at that bundle root or editing the
wrapper's tool path. In a non-interactive SSH session their plain `sudo`
calls need an interactive TTY or passwordless sudo; otherwise use the
direct CLI with piped `sudo -S`.

The repository also retains `kr260_axil_tool.c` (standalone live ANC),
`kr260_audio_tool.c` (standalone WAV DMA), `kr260_fxlms_tool.c` (early
BRAM-register port), plus `audioplayer_c.c`, `dma_audio_driver_c.c`, and
`software-prototypes/` from prior designs or investigations. They are
not the matching control software for the REC2 bitstream; use
`kr260_anc_tool.c` for this image.
