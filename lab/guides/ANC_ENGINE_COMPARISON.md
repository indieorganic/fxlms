# Third core: anc-engine on KR260

## Current workflow: FXE3

The current candidate is **FXE3**, built as `kr260_axil_dma_engine3_top.xsa`
and packaged separately in `app_axil_dma_engine3/`. Use the matching tool.
Current commands, gain/manifest requirements, protection, and build instructions:
[FXE3 operator reference](../../docs/shared_anc_fxe3.md).
The FXE2 bundle remains available as the established engine comparison baseline.

## Historical workflow below

The following records the original port and experiments. Its FXA1/FXE1 build
destinations, old fitter signatures, and command examples are historical; do not
run them with the current tool.

The combined FPGA implements three selectable ANC controllers: our existing
Q1.23 FxLMS (`CW_MODE=2`), the Aurras-inspired fixed FIR (`5`), and anc-engine
(`6`). The new image identifies as **FXE1**, `0x46584531`. All three share the
same I2S interface, microphone gains, DAC gain/limiter and raw stereo DDR capture.

## Source and port

Upstream: <https://github.com/shahirAhmed06/anc-engine>, revision
`dccd0f13ee2a3b462628ede64b141d3099c7cda2`, Apache-2.0. The original C sources,
LICENSE and NOTICE are in `third_party/anc-engine/`. The FPGA implementation
is `kr260_dma/fpga/rtl/anc_engine_core.sv`.

This is an RTL adaptation of the upstream **adaptive FxLMS** algorithm.
It retains these distinguishing features:

- Q15 audio and secondary-path taps, Q14 weights clamped to ±4.
- First differences of filtered reference and error for the weight update.
- Power-based normalization using a bounded binary shift (−3 through +8).
- Rounded products, output/internal saturation counters and weight-clamp count.
- Fast/slow divergence watchdogs, a 250 ms mute/relearn, and a one-second
  convergence supervisor that resets weights if error power exceeds reference.

| Setting | Upstream default | KR260 implementation |
|---|---:|---:|
| Sample rate | 16 kHz | 24 kHz |
| Controller taps | 32 | 1024, 42.67 ms |
| Secondary-path taps | 16 | 750, 31.25 ms |
| Filtered-reference accumulator | Signed 32 bits | Signed 64 bits |
| Input/output interface | Q15 | Q1.23 outside; Q15 inside |
| Nominal mu / gradient shift | 24576 / 29 | 24576 / 34 (step ÷32) |

The longer filters retain our measured path window. The wider accumulator
avoids signed overflow for long FIRs. Input and path conversion takes bits
23:8 (arithmetic truncation); output is Q15 shifted left eight bits. This
preserves the algorithm's 16-bit arithmetic rather than disguising it as a
24-bit equivalent. Small path coefficients can quantize to zero.
Runs start with zero adaptive weights. Upstream's optional host warm-start
weight API is not exposed by this first FPGA port.

The sample-rate change scales watchdog hold counts to 96, 1200, 6000 and
24000 samples. EMA shifts, normalization bounds and mu are unchanged. The
gradient shift is increased by five, reducing the effective step by 32 for
the 32-times-longer adaptive filter. A synthetic 400 Hz test with the original
step tripped the watchdog; shift 34 gave 19.45 dB tail reduction without output
saturation or watchdog trips over that short test. This is a tuning check,
not physical-room acceptance. Reproduce with
`python3 kr260_dma/fpga/sim/anc_engine/sweep_step.py`; see `step_sweep.json`
in the result directory. Upstream performance claims do not transfer automatically to these
longer filters or our physical setup. The upstream live demo itself uses a
virtual secondary path; it is not an independent physical-room acceptance test.

## RTL interface and schedule

`start_anc` clears adaptive state and histories while preserving loaded path
coefficients. Reset clears everything, including the path. Upload all 750 path
words after reset and before enabling mode 6. `sample_tick` accepts the signed
`x_in` and `err_in` frame while `idle` is high. `y_valid` pulses once the output
and adaptive update are complete. A software mode change lets an active sample
finish before its response is disconnected.

Parallel serial MACs compute the controller and filtered reference; a pipelined
update walks the weights. Normal processing takes **2059 PL clocks** at the
1024-tap configuration, below the 4096-clock fault timeout and the approximately
4167 clocks available per 24 kHz frame at 100 MHz. Restart clearing takes 1024
clocks; the live wrapper waits for `idle` while its FIFO receives new ADC data.

Diagnostic words reuse the SHAT read-address register at addresses 750–773:
each counter uses a low-24/high-8 pair. Existing SHAT addresses 0–749 retain
their meaning. Read after stopping processing to obtain a coherent snapshot.
The tool appends `engine_*` values to the capture markers and prints them.
Fields are output/internal saturations, weight clamps, watchdog trips and mute
remaining, filtered/reference/error/output powers, normalization shift,
supervisor trips and processed sample count.

## Build and verify

```bash
python3 kr260_dma/fpga/sim/anc_engine/run_reference.py --small
python3 kr260_dma/fpga/sim/anc_engine/run_reference.py
cd kr260_dma/fpga/sim
./run_units.sh
cd ..
/data/tools/Xilinx/Vivado/2024.2/bin/vivado -mode batch -source build_axil_dma_record.tcl
```

The reference runner generates a temporary configured copy of the original C,
then compares every RTL output and all 12 diagnostic words per frame, plus every
final weight. Cases exercise tones, random inputs and long path tails, watchdog
mute/recovery, supervisor reset, full-scale saturation and repeated starts.
The full live wrapper test checks 600 frames against C through both CDC FIFOs,
including restart and disable during an active computation. The unit suite also
retains FxLMS, Aurras, register and recording regressions.

The build writes `kr260_axil_dma_engine_top.xsa`. Package its matching implemented
`.bin` as `app_axil_dma_engine/kr260_axil_dma_top.bit.bin` with the shared DTBO and
shell JSON. Compile `kr260_dma/sw/kr260_anc_tool.c` on the board using
`gcc -O2 -Wall -Wextra -o kr260_anc_tool kr260_anc_tool.c -lm -lpthread`.
The tool rejects engine commands on older images; FxLMS/Aurras remain available.

## Run and compare

Discover register/DMA UIO numbers before using the following commands. Identify
the speaker path with the existing `identify-record` command, at the same
microphone gains and speaker setting. Load the resulting 750 Q1.23 coefficients.

```bash
sudo ./kr260_anc_tool engine-record -r /dev/uio5 -u /dev/uio4 \
  -s fresh_id_shat.hex -o engine_run -t 14 -g 0 \
  --ref-gain 0.5 --err-gain 0.5
sudo ./kr260_anc_tool engine-live -r /dev/uio5 -s fresh_id_shat.hex \
  -t 10 -g 0 --ref-gain 0.5 --err-gain 0.5
```

`engine-record` uses the same three-second before/after baselines as
`live-record`/`aurras-record`, with at most 30 seconds total. It saves raw
reference/error WAVs and ANC frame markers. `engine-live` runs without recording.
Both engine commands now default to `-g 0`; this cannot establish acoustic
attenuation. The first +0.25 acoustic trial increased error AC RMS by 31.10 dB,
with a dominant component near 11.2 kHz and 24,846 clipped raw error samples.
The upstream watchdog did not trip. Treat that output configuration as failed;
bandwidth, effective secondary-path phase/gain and protection thresholds need
validation before another audible engine run. Internal saturation counters
describe controller arithmetic, not the physical error ADC's clipping.

The algorithm assumes `e = d + S*y` and **subtracts** its weight gradient. Use
the physical sign represented by the measured `S`; do not copy the legacy
FxLMS output polarity without checking it. Include output gain, error-channel
gain and actual transport delay in the effective path model. A gain change
after identification changes that model.

Compare identical source noise, positions and input gains; report each output
gain/polarity and actual speaker level. Check error AC RMS and spectrum,
convergence windows, clipping, raw-record overflow and FPGA live faults.
Also inspect `engine_wd_trips`, `engine_sup_trips`, `engine_sat_*` and
`engine_w_clamps`: a valid transport run can still have a diverging or repeatedly
resetting controller. The supervisor's error/reference comparison depends on
microphone placement and gain; error louder than reference alone does not prove
that ANC caused the increase in an arbitrary acoustic layout.

Build, hardware and comparison evidence belongs in
`lab/results/2026-10-14_anc_engine_port/`.
