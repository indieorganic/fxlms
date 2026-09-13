# ZU15EG FxLMS Verification Platform Plan

## 1. Purpose

This document defines an FPGA and PetaLinux verification platform for the FxLMS active-noise-cancellation core. The platform will:

- Boot PetaLinux from an SD card on the Zynq UltraScale+ MPSoC.
- Read test WAV files from Linux userspace.
- Transfer audio frames between DDR and programmable logic using DMA.
- Exercise the FxLMS core in deterministic replay and closed-loop modes.
- Capture output and debug streams for comparison with the MATLAB model.
- Play and record audio through an I2S interface.
- Support a final live acoustic ANC test using physical microphones and a loudspeaker.

The first goal is reproducible, bit-accurate verification. Live audio is a later integration stage because it introduces codec, clock, transducer, and acoustic-path variables.

## 1.1 Current implementation status

Phases 4 and 5 are implemented in the checked-in RTL. This document remains
the platform-level plan; the current interfaces and behavior are specified by
the Phase 4 and Phase 5 documents and source files.

- Phase 3 replay, Phase 4 digital closed loop, and Phase 5 live ANC share one
  FxLMS core selected by `MODE=0/1/2` through `fxlms_core_arbiter.sv`.
- `MODE=3` is the I2S service mode: normal 24 kHz WAV playback uses
  `i2s_playback_stream.sv`; `LOOPBACK_CTRL` selects a separate approximately
  44.1 kHz `i2s2_axis_engine.sv` direct RX-to-TX diagnostic path.
- The AXI/control `pl_clk` is 80 MHz. The live audio MMCM is driven by the
  ZU15MINI X6 100 MHz differential oscillator (`PL_CLK_P/N`) and produces
  approximately 24.57265 MHz RX and 49.14530 MHz TX clocks.
- Phase 4 and Phase 5 simulation/synthetic regressions pass; board timing,
  vendor DMA behavior, codec electrical checks, and acoustic ANC remain
  hardware gates.

## 2. Existing Vivado project

The base project is located at `fpga/audio_dma` and targets:

```text
Device: xczu15eg-ffvb1156-2-i
Vivado: 2024.2
Block design: design_1
```

The project currently contains only a Zynq UltraScale+ Processing System instance. Its generated wrapper has no external ports. The current processing-system configuration enables SD0, SD1, UART0, and GEM3, but the interfaces needed for PL integration are disabled:

- PL clock 0 is disabled.
- PS-to-PL AXI masters are disabled.
- PL-to-PS DDR AXI slaves are disabled.
- Fabric interrupts are disabled.
- Fabric reset outputs are disabled.

The existing XDC contains several board-specific clock, reset, and Si5338 signals, but it does not define I2S pins. Board schematic information is required before assigning codec or I2S pins.

Generated Vivado output directories should not be treated as primary source. The completed platform should have a Tcl-based build that recreates the block design, address map, wrapper, and output products from checked-in sources.

## 3. System architecture

```text
                         Zynq UltraScale+ PS
                  +-----------------------------+
SD card ----------| PetaLinux                   |
                  | fxlms_test userspace tool   |
                  | reserved DMA buffers        |
                  +------+----------------------+
                         | DDR / AXI HP or HPC
                         |
                  +------v----------------------+
                  | AXI DMA                     |
                  | MM2S input / S2MM capture   |
                  +------+----------------------+
                         | AXI4-Stream, 64 bits
                  +------v----------------------+
                  | Audio stream router         |
                  | frame pacing and FIFOs      |
                  +---+------------+------------+
                      |            |
             +--------v--+   +-----v----------+
             | FxLMS     |   | I2S RX/TX      |
             | wrapper   |   | codec control  |
             +-----+-----+   +-----+----------+
                   |               |
             +-----v------+        +--- physical audio
             | Digital    |
             | plant FIR  |
             +------------+
```

The stream router selects among file replay, a digital closed loop, and live I2S. The same capture path returns results to DDR in every mode.

## 4. Verification modes

### 4.1 Deterministic vector replay

This is the first FxLMS hardware test. Software supplies recorded or MATLAB-generated samples without depending on a physical audio path.

Identification input contains:

- Channel 0: `probe_in`
- Channel 1: `mic_in`

ANC input contains:

- Channel 0: reference `x_in`
- Channel 1: residual/error `err_in`

The result stream contains at least `y_out` and an associated status or debug channel. This mode is deterministic and supports exact comparison with MATLAB. It verifies the FxLMS datapath but does not independently close the secondary-path feedback loop.

### 4.2 Digital closed-loop ANC

This is the principal system-level verification mode. Software supplies:

- Channel 0: reference signal `x[n]`
- Channel 1: primary disturbance `d[n]`

A programmable FIR in PL models the true secondary path:

```text
ysec[n] = S_test(z) * y[n]
e[n]    = d[n] - ysec[n]
```

The resulting `e[n]` feeds the FxLMS core. Secondary-path coefficients come from MATLAB or from a prior identification run. The captured stream should contain `y[n]` and `e[n]`; optional debug capture can include `ysec[n]`, `xf[n]`, cycle count, and saturation flags.

This mode verifies adaptive behavior without codec and acoustic uncertainty.

### 4.3 Live I2S acoustic ANC

In live mode:

- One ADC channel provides the reference microphone.
- A second ADC channel provides the error microphone.
- `y_out` drives a DAC and loudspeaker.

Online identification must include the codec, reconstruction filter, amplifier, speaker, room, microphone, and I2S buffering delay. Start live testing with adaptation disabled and output muted, then enable conservative output gain, limiting, and adaptation in controlled stages.

## 5. Vivado block design

### 5.1 Processing-system interfaces

Enable:

- `pl_clk0` at 80 MHz for AXI control, DMA, and the FxLMS core.
- The live audio MMCM input is the separate X6 100 MHz differential
  `PL_CLK_P/N` clock.
- One fabric reset output.
- `M_AXI_HPM0_FPD` for PS access to PL control registers.
- `S_AXI_HP0_FPD` or `S_AXI_HPC0_FPD` for DMA access to DDR.
- One `IRQ_F2P` input, expanded with `xlconcat` as necessary.

Use `proc_sys_reset` to generate synchronized resets. Keep audio clocks in separate clock domains and cross streams using asynchronous AXI-stream FIFOs.

### 5.2 Required PL blocks

- AXI SmartConnect for the AXI-Lite control path.
- AXI SmartConnect for the DDR data path.
- AMD AXI DMA with MM2S and S2MM channels.
- AXI-stream data-width or subset converters if required.
- Input and output AXI-stream FIFOs.
- FxLMS platform wrapper.
- AXI-Lite control and status registers.
- Audio frame unpacker and packer.
- Sample-rate generator and deadline monitor.
- Programmable secondary-path FIR.
- I2S receiver and transmitter.
- Audio clock generator or Si5338 control path.
- Interrupt concatenation.
- Optional ILA instances during bring-up.

Use the standard AMD AXI DMA for the first implementation. The experimental `rtl/anc_pcm_dma_axi64.sv` is not yet suitable as the platform DMA because its AXI-Lite implementation requires address and data to arrive in the same cycle. It can be reconsidered after protocol repair and independent verification.

## 6. Audio data format

Use a 64-bit internal audio frame:

| Bits | Definition |
|---:|---|
| 23:0 | Channel 0 signed Q1.23 sample |
| 31:24 | Channel 0 flags or zero |
| 55:32 | Channel 1 signed Q1.23 sample |
| 63:56 | Channel 1 flags or zero |

Recommended channel meanings are:

| Mode | Channel 0 | Channel 1 |
|---|---|---|
| Identification replay input | Probe | Identification microphone |
| ANC replay input | Reference `x` | Residual `e` |
| Digital closed-loop input | Reference `x` | Primary disturbance `d` |
| Live I2S input | Reference microphone | Error microphone |
| Result output | Controller output `y` | Residual `e` |

Userspace converts WAV PCM formats to and from Q1.23. Hardware therefore has one numerical representation independent of whether a WAV file stores 16-, 24-, or 32-bit PCM.

DMA buffers should contain only complete 64-bit frames. End-of-file handling must accept a short final DMA buffer without adding an unintended adaptive-filter sample.

The MODE=3 direct loopback diagnostic is an exception to the normal 64-bit
DMA frame path: its standalone `i2s2_axis_engine` carries one 24-bit sample
per 32-bit AXI word and does not consume MM2S. It selects one RX channel and
duplicates it to both TX channels.

## 7. FxLMS platform wrapper

The current core must not connect directly to an unconstrained audio stream. Add a wrapper with:

- AXI-stream input and output handshakes.
- Input skid FIFO and output FIFO.
- Atomic latching of all fields belonging to an accepted sample.
- `sample_valid` and `sample_ready` behavior.
- File-replay, digital-plant, and live-I2S routing.
- Programmable sample pacing.
- Coefficient load and readback.
- Output gain, saturation, limiter, mute, and ramp control.
- Accepted, completed, dropped, late, and saturated sample counters.
- Maximum and current processing-cycle counters.
- Processing timeout and safe-mute response.
- Correct identification completion status and interrupt.

This wrapper must resolve two existing core issues:

1. `id_done` is never asserted.
2. `mic_in` and `err_in` are consumed hundreds of clocks after `sample_tick` without being latched.

The initial build should require even `PATH_LEN` and `CTRL_LEN`, matching the core's two-tap ANC processing loop. Add elaboration checks for those constraints.

## 8. Performance and clocking

The implemented AXI/FxLMS core clock is 80 MHz, so the available clocks per
sample are approximately:

| Sample rate | Clocks per sample |
|---:|---:|
| 8 kHz | 12,500 |
| 16 kHz | 6,250 |
| 24 kHz | 3,333 |
| 48 kHz | 2,083 |

For the default 24 kHz configuration, the existing sequential architecture
requires approximately 2,627 clocks/sample for ANC; Phase 4 adds the
750-tap digital-plant wait, and Phase 5's live path is paced by the RX audio
frame while the core runs in this same 80 MHz domain. The synthetic suite
measures the live ID transaction at about 3,070–3,071 clocks, within the
3,333-clock nominal frame budget in simulation.

The historical estimates were:

- Identification: 750 dot-product clocks, 750 power clocks, 64 divider clocks, and 750 update clocks.
- ANC: 525 dot-product clocks and approximately 525 update clocks.

The hardware deadline monitor still detects late samples. Any future 48 kHz
FxLMS configuration must be checked using its larger 1500/2100 tap counts;
the current sequential identification architecture is not a supported 48 kHz
ANC configuration.

For 8/16/24/48 kHz audio, use a 12.288 MHz or 24.576 MHz audio master clock. If 44.1 kHz-family rates are later required, add 11.2896 MHz or 22.5792 MHz support. Confirm whether the board codec or FPGA is the I2S clock master.

## 9. Control register map

The compact implemented map is in `rtl/axi_control_regs.sv` and is the
authoritative interface. It uses the existing UIO control region; there is no
separate Phase 4/5 register window. The Phase 4/5 documents list the complete
implemented offsets through `0x80`, including coefficient windows, audio
status, recording, ID, watchdog, and loopback controls. The larger map below
is a future platform expansion and is not implemented as written.

Reserve one 64 KiB AXI-Lite region, with a proposed base address of `0xA000_0000` subject to Vivado address assignment.

| Offset | Register |
|---:|---|
| `0x000` | Version and build ID |
| `0x004` | Capability flags |
| `0x008` | Control: reset, start ID, start ANC, stop |
| `0x00C` | Status: idle, ID active/done, ANC active, error |
| `0x010` | Verification mode |
| `0x014` | Sample rate |
| `0x018` | Path length |
| `0x01C` | Controller length |
| `0x020` | Identification step, Q1.23 |
| `0x024` | ANC step, Q1.23 |
| `0x028` | Output gain and limiter configuration |
| `0x02C` | Stream and sample-format configuration |
| `0x030` | Interrupt enable |
| `0x034` | Interrupt status, write-one-to-clear |
| `0x040` | Accepted sample count |
| `0x044` | Completed sample count |
| `0x048` | Dropped or late sample count |
| `0x04C` | Saturation count |
| `0x050` | Maximum processing cycles |
| `0x054` | Current or last processing cycles |
| `0x058` | FIFO underflow and overflow count |
| `0x060` | Digital-plant control |
| `0x100` | Debug snapshot base |
| `0x1000` | Estimated secondary-path coefficient window |
| `0x2000` | Controller coefficient window |
| `0x4000` | Digital-plant coefficient window |

The first version can use AXI-Lite coefficient windows. A later version should use DMA or a BRAM access controller for large coefficient transfers.

All status semantics must be documented as pulse, sticky, or live state. Error and interrupt status should be sticky until explicitly cleared.

## 10. PetaLinux integration

### 10.1 Device tree

Describe:

- The AXI DMA MM2S and S2MM channels.
- FxLMS control-register address space.
- DMA and FxLMS interrupts.
- Reserved contiguous DMA memory or a DMA-buffer allocator.
- I2S controller, codec, and audio clocks.
- UIO mapping if UIO is selected for control registers.

### 10.2 Userspace DMA

Use a supported buffer-allocation mechanism such as reserved contiguous memory, `udmabuf`, or DMA heap. A small platform driver may expose buffer mapping and DMA submission through `mmap` and `ioctl`. UIO is suitable for FxLMS control registers and interrupts but does not by itself solve DMA address translation or cache coherency.

Do not translate arbitrary userspace virtual addresses or use `/dev/mem` as the production DMA-buffer mechanism. DMA ownership, physical addressing, cache maintenance, and completion synchronization must be explicit.

### 10.3 Userspace application

Implement a command-line tool named `fxlms_test` with operations such as:

```bash
fxlms_test info
fxlms_test load-shat shat_q23.bin
fxlms_test identify --probe probe.wav --mic mic.wav
fxlms_test replay --input test_stereo.wav --output result.wav
fxlms_test closed-loop --input xd.wav --plant secondary.bin --output result.wav
fxlms_test live --seconds 30 --record capture.wav
fxlms_test dump-coefficients output_dir/
```

The application will:

- Parse RIFF/WAV headers and validate PCM format.
- Convert PCM samples to and from signed Q1.23.
- Fill and drain ping-pong DMA buffers.
- Configure and start the FxLMS wrapper and DMA.
- Wait using interrupts with a timeout.
- Stop and recover cleanly on error or user request.
- Write result WAV files and a machine-readable metadata report.
- Report RMS, peak, clipping, dropped samples, and noise reduction.
- Optionally compare output with MATLAB reference vectors.

## 11. I2S subsystem

As built, the Phase 5 live/playback path is fixed to the X6-derived
approximately 24 kHz RX and 48 kHz TX domains. The MODE=3 direct loopback
diagnostic is a separate approximately 44.1 kHz engine. The generic multi-rate
list below remains a future extension; it is not a claim that the current
bitstream supports all listed rates.

Initially support:

- Stereo input and output.
- 16-, 24-, and 32-bit I2S slots.
- 8, 16, 24, and 48 kHz sample rates.
- Independent RX and TX FIFOs.
- FPGA-master or codec-master selection if supported by the board.
- Digital loopback.
- Underflow and overflow detection.
- Output mute, gain ramp, and saturation limiting.
- Codec configuration through I2C if required.

Before implementing pins or codec initialization, obtain and verify:

- Codec part number and schematic page.
- I2S data, bit-clock, word-select, and master-clock pins.
- FPGA I/O bank voltage and I/O standards.
- Codec I2C bus and address.
- Codec reset, amplifier enable, and mute pins.
- Clock-master relationship and supported clock ratios.

The current XDC is not sufficient to infer these safely.

## 12. Verification plan

### 12.1 RTL simulation

- Repair and verify `id_done`.
- Verify atomic sample capture and ready/valid behavior.
- Compare identification outputs and all learned coefficients with MATLAB.
- Compare deterministic ANC output with MATLAB.
- Test backpressure and FIFO overflow/underflow.
- Test zero, impulse, extrema, and alternating-sign Q1.23 inputs.
- Compare RTL and MATLAB saturation counts.
- Verify timeout and missed-deadline handling.
- Verify the digital secondary-path FIR independently.
- Add AXI4, AXI-Lite, and AXI-stream protocol assertions.

### 12.2 FPGA bring-up tests

1. Boot PetaLinux from SD and verify UART and Ethernet.
2. Read the PL build/version registers.
3. Run DDR DMA loopback with counter patterns.
4. Run AXI-stream backpressure and short-buffer tests.
5. Run Q1.23 WAV loopback and require exact recovery.
6. Run deterministic FxLMS replay against MATLAB vectors.
7. Run digital closed-loop ANC and compare residual-noise reduction.
8. Run I2S digital loopback.
9. Play and record known tones through the codec.
10. Run live secondary-path identification at limited amplitude.
11. Run live ANC with mute, gain, and timeout safety enabled.

### 12.3 Acceptance criteria

- No dropped, duplicated, or reordered samples in a 30-minute 24 kHz run.
- No DMA response errors or FIFO overflow/underflow.
- Every accepted sample produces one completion and one ANC output.
- Every sample finishes before its configured deadline.
- Deterministic replay is bit-exact with MATLAB, or every arithmetic difference is documented and bounded.
- Digital closed-loop noise reduction agrees with MATLAB within a defined tolerance.
- Reset, abort, end of file, and short final buffers recover without stale output.
- Hardware automatically mutes output on timeout, stream failure, reset, or software loss.

## 13. Implementation phases

### Phase 1: Reproducible PS/PL foundation

- Export or recreate the PS configuration in Tcl.
- Enable PL clock, reset, HPM, HP/HPC, and fabric interrupt interfaces.
- Add version and scratch registers.
- Generate bitstream and XSA reproducibly.
- Build and boot the PetaLinux SD image.

Exit criterion: Linux reads and writes PL registers and receives a test interrupt.

### Phase 2: DMA and WAV loopback

- Add AXI DMA, SmartConnect, and stream FIFOs.
- Define the 64-bit audio frame.
- Add reserved-memory or DMA-buffer support.
- Implement basic userspace WAV conversion and ping-pong DMA.

Exit criterion: WAV-to-DDR-to-PL-to-DDR-to-WAV loopback is bit-exact.

### Phase 3: Deterministic FxLMS replay

- Repair the core interface and add the platform wrapper.
- Add coefficient access, status counters, and interrupts.
- Replay MATLAB identification and ANC vectors.

Exit criterion: the hardware result meets the agreed MATLAB comparison policy with no missed deadlines.

### Phase 4: Digital closed loop

- Add the programmable secondary-path FIR.
- Stream reference and disturbance samples.
- Feed calculated residual error back to FxLMS.
- Capture output, error, statistics, and final coefficients.

Exit criterion: measured noise reduction and adaptive coefficients are consistent with MATLAB.

### Phase 5: I2S and codec

- Confirm schematic and pin assignments.
- Add audio clocks, I2S RX/TX, codec control, and constraints.
- Verify loopback, playback, and recording.
- Connect live FxLMS with mute and limiter safety.

Exit criterion: reliable full-duplex audio followed by a controlled live ANC demonstration.

### Phase 6: Automation and regression

- Add noninteractive Vivado build and XSA export scripts.
- Add PetaLinux configuration and device-tree fragments.
- Add test manifests, automatic MATLAB comparison, and result reports.
- Preserve build ID, register configuration, WAV metadata, and coefficient files for every run.

Exit criterion: a clean checkout can produce the FPGA image and execute the deterministic hardware regression using documented commands.

## 14. Immediate decisions and prerequisites

Before detailed implementation, resolve:

1. Board and codec schematic details, especially I2S and I2C connectivity.
2. Exact PetaLinux release aligned with Vivado 2024.2.
3. Userspace DMA mechanism: existing platform driver, `udmabuf`, DMA heap, or a new minimal driver.
4. Whether `S_AXI_HP0_FPD` or coherent `S_AXI_HPC0_FPD` is preferred.
5. Required maximum sample rate and filter lengths.
6. Exact deterministic comparison policy: bit-exact output or bounded error.
7. Whether coefficient memories must be readable during operation or only while stopped.

The recommended first milestone is the reproducible PS/PL foundation followed by DMA WAV loopback. Live I2S and acoustic ANC should begin only after deterministic replay and the digital closed loop pass.
