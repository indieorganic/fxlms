# ZU15MINI to Pmod I2S2 Connection Plan

## 1. Purpose

This document defines the physical and FPGA-level connection of a Digilent Pmod I2S2 to the ZU15MINI FMC connector through an ALINX FL1010-V adapter.

The resulting system provides:

- Two synchronized analog microphone inputs through the Pmod stereo ADC.
- Left ADC channel as the FxLMS reference microphone.
- Right ADC channel as the FxLMS error microphone.
- One mono FxLMS anti-noise output duplicated to both Pmod DAC channels.
- Signed 24-bit live I2S with approximately 24 kHz RX and 48 kHz TX clocks,
  plus a separate approximately 44.1 kHz diagnostic loopback engine.
- File capture and playback through the planned userspace DMA platform.

The proposal is based on:

- `boards/ZU15MINI_USER_MANUAL.pdf`
- `boards/ZU15MINI_SCH_RevB.pdf`
- `boards/FL1010-V_USER_MANUAL.pdf`
- `boards/pmodi2s2_sch.pdf`
- `boards/Pmod I2S2 Reference Manual - Digilent Reference.html`

## 2. Electrical configuration

The ZU15MINI FMC LA signals are connected to ZU15EG banks 66 and 67. The board schematic identifies these banks as 1.8 V banks. The FL1010-V inserts TXB0106 bidirectional translators between the FMC signals and its J2/J3 expansion headers.

Before connecting the Pmod:

1. Power off the ZU15MINI.
2. Set the FL1010-V expansion-side voltage jumper to `J14`, selecting 3.3 V I/O.
3. Set the Pmod I2S2 `JP1` jumper to `SLV`.
4. Confirm the FL1010-V J3 I/O-side voltage is 3.3 V with a multimeter.
5. Confirm the selected J3 power pin is 3.3 V, not 5 V.
6. Connect both Pmod ground pins and both Pmod VCC pins.

Do not use the FL1010-V `J15` 5 V I/O setting. Do not connect the Pmod VCC pins to FL1010-V J3 pin 2, which is a 5 V supply.

The live audio clocks are below 4 MHz for BCLK and the direct-loopback clock
is approximately 22.59 MHz MCLK. These are within the FL1010-V manual's
documented 60 Mbps limit for translation from a 1.8 V FMC side to a 3.3 V
expansion side. Keep jumper wires short and provide adjacent ground returns
where practical.

## 3. Physical signal assignment

### 3.1 I2S signals

Use the following eight consecutive FL1010-V J3 signal pins:

| Pmod J1 | Pmod signal | FPGA direction | FL1010-V | FMC signal | ZU15EG package pin | FPGA I/O standard |
|---:|---|---|---:|---|---|---|
| 1 | D/A MCLK | Output | J3 pin 3 | LA15_N | `AA1` | LVCMOS18 |
| 2 | D/A LRCK | Output | J3 pin 4 | LA15_P | `AA2` | LVCMOS18 |
| 3 | D/A SCLK | Output | J3 pin 5 | LA16_N | `Y1` | LVCMOS18 |
| 4 | D/A SDIN | Output | J3 pin 6 | LA16_P | `Y2` | LVCMOS18 |
| 7 | A/D MCLK | Output | J3 pin 7 | LA11_N | `V7` | LVCMOS18 |
| 8 | A/D LRCK | Output | J3 pin 8 | LA11_P | `V8` | LVCMOS18 |
| 9 | A/D SCLK | Output | J3 pin 9 | LA00_N | `Y3` | LVCMOS18 |
| 10 | A/D SDOUT | Input | J3 pin 10 | LA00_P | `Y4` | LVCMOS18 |

The FMC signals form nominal differential pairs, but this design uses each pin independently as single-ended LVCMOS18 through the FL1010-V translators. Do not enable LVDS or differential termination.

### 3.2 Power

| Pmod J1 | Function | FL1010-V connection |
|---:|---|---|
| 5 | GND | J3 pin 1 or another documented J3 ground |
| 6 | 3.3 V VCC | J3 pin 39 or 40 |
| 11 | GND | J3 pin 1 or another documented J3 ground |
| 12 | 3.3 V VCC | J3 pin 39 or 40 |

Verify header orientation before wiring. A mirrored 2-by-6 Pmod connection can place power on a signal pin.

## 4. Proposed Vivado top-level ports and constraints

Use these top-level ports:

```systemverilog
output logic i2s_dac_mclk;
output logic i2s_dac_lrclk;
output logic i2s_dac_bclk;
output logic i2s_dac_sdata;

output logic i2s_adc_mclk;
output logic i2s_adc_lrclk;
output logic i2s_adc_bclk;
input  logic i2s_adc_sdata;
```

Proposed XDC:

```tcl
# Pmod I2S2 DAC / line-out interface
set_property PACKAGE_PIN AA1 [get_ports i2s_dac_mclk]
set_property PACKAGE_PIN AA2 [get_ports i2s_dac_lrclk]
set_property PACKAGE_PIN Y1  [get_ports i2s_dac_bclk]
set_property PACKAGE_PIN Y2  [get_ports i2s_dac_sdata]

# Pmod I2S2 ADC / line-in interface
set_property PACKAGE_PIN V7 [get_ports i2s_adc_mclk]
set_property PACKAGE_PIN V8 [get_ports i2s_adc_lrclk]
set_property PACKAGE_PIN Y3 [get_ports i2s_adc_bclk]
set_property PACKAGE_PIN Y4 [get_ports i2s_adc_sdata]

set_property IOSTANDARD LVCMOS18 [get_ports {
    i2s_dac_mclk
    i2s_dac_lrclk
    i2s_dac_bclk
    i2s_dac_sdata
    i2s_adc_mclk
    i2s_adc_lrclk
    i2s_adc_bclk
    i2s_adc_sdata
}]

set_property SLEW SLOW [get_ports {
    i2s_dac_mclk
    i2s_dac_lrclk
    i2s_dac_bclk
    i2s_dac_sdata
    i2s_adc_mclk
    i2s_adc_lrclk
    i2s_adc_bclk
}]

set_property DRIVE 8 [get_ports {
    i2s_dac_mclk
    i2s_dac_lrclk
    i2s_dac_bclk
    i2s_dac_sdata
    i2s_adc_mclk
    i2s_adc_lrclk
    i2s_adc_bclk
}]
```

Do not assign output drive strength to `i2s_adc_sdata` because it is an FPGA input.

## 5. Pmod operating mode

The Pmod I2S2 contains:

- Cirrus Logic CS5343 stereo ADC for line input.
- Cirrus Logic CS4344 stereo DAC for line output.

Set ADC jumper `JP1` to slave mode. The FPGA supplies MCLK, LRCK, and SCLK/BCLK to both converters. This keeps ADC sampling, DAC playback, and FxLMS sample timing in one clock domain.

Use the same logical clocks on the two sets of FPGA pins:

```text
i2s_dac_mclk  = audio_mclk
i2s_adc_mclk  = audio_mclk

i2s_dac_lrclk = audio_lrclk
i2s_adc_lrclk = audio_lrclk

i2s_dac_bclk  = audio_bclk
i2s_adc_bclk  = audio_bclk
```

Separate FPGA pins are retained for the ADC and DAC clock inputs. This avoids splitting one translated FL1010-V output between two physical Pmod inputs and simplifies probing and timing constraints.

## 6. Audio clock plan

The live ANC path uses separate RX and TX audio clock domains:

| Domain | Source | MCLK | BCLK/SCLK | LRCK |
|---|---|---:|---:|---:|
| Domain | Source | MCLK | BCLK/SCLK | LRCK |
| RX/live ANC | X6 MMCM CLKOUT0, ~24.57265 MHz | ~6.14316 MHz | ~1.53579 MHz | ~23.9967 kHz |
| TX/live ANC and WAV playback | X6 MMCM CLKOUT1, ~49.14530 MHz | ~12.28633 MHz | ~3.07158 MHz | ~47.9935 kHz |
| Direct MODE=3 loopback | 80 MHz `pl_clk` MMCM, ~22.58998 MHz | ~22.58998 MHz | ~2.82375 MHz | ~44.1211 kHz |

Each stereo frame contains two 32-bit slots. Each slot carries a signed 24-bit sample left-aligned in the slot, followed by eight zero bits.

The RX and TX live clocks come from one X6 MMCM configuration with an exact
2:1 ratio. The standalone MODE=3 loopback engine has its own 512× LRCK clock
and is intentionally independent of the live path. The current source choice
is:

1. Use the ZU15MINI X6 100 MHz differential oscillator (`PL_CLK_P/N`) as the
   Vivado Clocking Wizard input. The current MMCM uses integer settings
   `M=115`, `D=13`, `O={52,26}` for approximately 24.57265/49.14530 MHz RX/TX
   clocks (exact 2:1), with the corresponding LRCK rates documented in the
   Phase 5 plan.
2. Use an external audio-family oscillator through a documented board or FL1010-V clock input if the codec frequency tolerance requires it.

The clock ratios must be exact even if the absolute sample frequency has a small error. ADC and DAC must not use unrelated clock dividers.

For the live RX clock, the implemented divider relationships are:

```text
MCLK  = source / 4
BCLK  = source / 16
LRCK  = source / 1024
```

## 7. I2S framing

Implement standard I2S timing:

- LRCK low identifies the left channel.
- LRCK high identifies the right channel.
- The channel MSB begins one BCLK after the LRCK transition.
- Transmit data changes on BCLK falling edges.
- Receive data is sampled on BCLK rising edges.
- Data is valid on the rising edge.
- Each channel occupies one 32-bit slot.

The ADC deserializer produces one atomic stereo frame:

```text
adc_left_q23  = reference microphone
adc_right_q23 = error microphone
```

The DAC serializer sends:

```text
dac_left_q23  = limited FxLMS y_out
dac_right_q23 = limited FxLMS y_out
```

Duplicating the mono output to both DAC channels makes external output-cable selection unimportant. A control register should allow either channel to be muted independently.

## 8. Microphone inputs

The Pmod I2S2 has a stereo line-level input. It is not a microphone preamplifier and does not provide the bias and gain required by a bare electret microphone.

Use either:

- Two powered microphone preamplifiers with line-level outputs.
- One stereo microphone preamplifier.
- Two active microphones that already provide line-level analog outputs.

Connect the 3.5 mm input as:

| TRS contact | Signal |
|---|---|
| Tip / left | Reference-microphone preamplifier output |
| Ring / right | Error-microphone preamplifier output |
| Sleeve | Common analog ground |

Confirm the physical channel mapping with a one-channel tone test. Provide software-controlled input-channel swap and sign inversion to handle cable wiring or analog-stage polarity.

## 9. FPGA audio architecture

```text
Pmod ADC left  -> reference channel -> x_in
Pmod ADC right -> error channel     -> err_in
                                           |
                                     FxLMS core
                                           |
                                    gain and limiter
                                           |
                                Pmod DAC left and right
```

Required FPGA blocks are:

- Audio clock generator and lock monitor.
- I2S ADC receiver.
- I2S DAC transmitter.
- Complete-stereo-frame input FIFO.
- Mono-output FIFO.
- FxLMS streaming wrapper.
- Output gain, limiter, mute, and ramp logic.
- AXI-Lite audio control and status registers.
- DMA routing for record, playback, and captured results.
- Optional ILA for initial bring-up.

The ILA should observe at least:

- MCLK, BCLK, and LRCK.
- ADC serial data and reconstructed left/right samples.
- DAC serial data and queued mono sample.
- FxLMS sample-valid, ready, and output-valid signals.
- FIFO overflow and underflow flags.

## 10. FxLMS sample transaction

Both microphone channels belong to the same ADC frame and must be presented atomically to the FxLMS wrapper.

Recommended sequence:

1. Receive the complete ADC left slot.
2. Receive the complete ADC right slot.
3. Commit both Q1.23 samples to a one-frame FIFO.
4. Wait until the FxLMS wrapper reports ready.
5. Present reference and error together and accept one sample transaction.
6. Wait for `y_valid`.
7. Apply gain, saturation, limiting, and mute control.
8. Queue the result for a subsequent DAC frame.

The wrapper must latch `x_in` and `err_in` when accepting the transaction. It must not depend on either input remaining stable during the core's multi-cycle calculation.

The processing and FIFO latency is part of the physical secondary path. Online secondary-path identification must measure the complete path, including:

- FxLMS wrapper latency.
- DAC serialization.
- DAC reconstruction filtering.
- Amplifier and loudspeaker delay.
- Acoustic propagation.
- Error microphone and preamplifier delay.
- ADC anti-alias filtering and serialization.

## 11. Control and diagnostics

The implemented compact register bank is authoritative for these functions;
see `rtl/axi_control_regs.sv` and the Phase 5 plan for offsets. The current
design provides audio enable/lock, channel swap and sign inversion, output
gain/mute/ramp/limiter, frame and saturation counters, peak meters, FIFO and
watchdog fault status, live recording, WAV playback, and selected-channel
loopback. It does not provide independent per-channel output mute or a
standalone DAC tone generator.

Add registers for:

- Audio enable and soft reset.
- Clock-lock and sample-rate status.
- Input channel swap.
- Per-channel input gain and sign inversion.
- Output gain.
- Output mute and ramp time.
- Limiter threshold.
- ADC and DAC frame counts.
- Input and output FIFO levels.
- FIFO overflow and underflow counts.
- FxLMS late-sample and timeout counts.
- ADC and DAC peak values.
- Live, loopback, playback, and record modes.

Clock loss, FIFO underflow, FxLMS timeout, reset, or software watchdog expiry must force the DAC output to digital zero.

## 12. Bring-up procedure

### 12.1 Electrical checks

1. Power the ZU15MINI and FL1010-V without the Pmod attached.
2. Confirm 1.8 V on the FMC-side translator supply.
3. Select J14 and confirm 3.3 V on the J3 I/O side.
4. Confirm the intended Pmod VCC and ground wires.
5. Power down and attach the Pmod.

### 12.2 Clock-only test

1. Keep DAC data at zero.
2. Generate the three clocks.
3. Measure all ADC and DAC clock pins at the Pmod connector.
4. Confirm approximately 6.143 MHz MCLK, 1.536 MHz BCLK, and 23.997 kHz RX LRCK; confirm approximately 12.286 MHz MCLK, 3.072 MHz BCLK, and 47.994 kHz TX LRCK.
5. Confirm that LRCK transitions occur at 32-bit slot boundaries.

### 12.3 DAC test

1. Start with digital zero and output mute asserted.
2. Connect a high-impedance line input or oscilloscope.
3. Ramp a low-amplitude 1 kHz tone onto the output.
4. Confirm both DAC channels.
5. Verify mute, gain ramp, limiter, and clipping counters.

### 12.4 ADC test

1. Apply a line-level tone to the left input only.
2. Confirm activity only in `adc_left_q23`.
3. Repeat with the right input.
4. Confirm sample polarity, 24-bit alignment, and clipping level.
5. Record the samples through DMA and inspect the WAV output.

### 12.5 Full-duplex loopback

The implemented direct loopback is a mono diagnostic path. Select either RX
reference/left or error/right and duplicate that sample to both DAC channels:

```text
ADC selected channel -> DAC left and DAC right
```

Verify continuous operation, selected-channel mapping, the approximately
44.1 kHz standalone clock, and the absence of sample loss. Full live ANC uses
the separate dual-domain RX/TX path described above.

For single-channel diagnostics, use the FPGA software loopback command:

```sh
./i2s_wav_tool loopback -S ref -n 30
./i2s_wav_tool loopback -S err -n 30
```

Each command duplicates the selected RX reference/left or error/right sample
to both DAC channels. It uses `MODE=3` and `LOOPBACK_CTRL` (`0x7c`) without
consuming the WAV playback DMA stream. Keep the output muted until clock lock,
channel selection, and input levels have been checked.

### 12.6 FxLMS bypass monitoring

1. Route ADC left to the reference input.
2. Route ADC right to the error input.
3. Keep the DAC muted and adaptation disabled.
4. Confirm exactly one atomic FxLMS input per LRCK frame.
5. Verify the processing deadline counter at 24 kHz.

### 12.7 Secondary-path identification

1. Position the loudspeaker and error microphone.
2. Apply a conservative identification probe through the DAC.
3. Monitor output peak and saturation counters.
4. Confirm the estimated path converges without clipping.
5. Export coefficients for comparison with an offline measurement.

### 12.8 Live ANC

1. Load conservative adaptation parameters.
2. Start with DAC mute asserted.
3. Enable the limiter and software watchdog.
4. Ramp output gain gradually.
5. Enable adaptation only after the clocks, streams, and path estimate are valid.
6. Automatically mute on any clock, FIFO, deadline, DMA, or software error.

## 13. Safety requirements

- Never use the FL1010-V 5 V I/O selection with the Pmod I2S2.
- Do not move Pmod jumper JP1 while powered.
- Do not connect bare microphones directly to the Pmod line input.
- Begin every DAC test with digital zero and mute asserted.
- Use an output limiter and sticky saturation counter.
- Add a software watchdog with hardware safe-mute behavior.
- Keep loudspeakers away from microphones during initial gain tests.
- Stop adaptation when the input clips or the audio clock loses lock.

## 14. Implementation order

1. Add top-level ports and reviewed XDC constraints.
2. Implement and simulate the 24 kHz clock divider and I2S framing.
3. Validate clocks at the disconnected FL1010-V header.
4. Connect the Pmod and validate DAC output.
5. Validate both ADC input channels.
6. Add full-duplex FIFO and DMA capture/playback.
7. Integrate the FxLMS wrapper in bypass mode.
8. Run secondary-path identification.
9. Enable controlled live ANC.

This eight-signal J3 mapping is compact, remains within the ZU15MINI's 1.8 V FMC HP banks, uses the FL1010-V's 3.3 V translation, and supports fully synchronized stereo input with mono ANC output.
